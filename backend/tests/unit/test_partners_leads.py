"""Marketers' areas, activation requests and deductions (owner 21-12b), on
real PostgreSQL (fixture socket only)."""
from decimal import Decimal

import pytest
from sqlalchemy import select

from test_partners_engine import S, _partner, pg  # noqa: F401  (fixture)


def test_world_lists_have_no_israel_and_palestine_is_whole():
    from app.domain.services.partners import geo
    cs = geo.countries()
    codes = {c["code"] for c in cs}
    assert len(cs) >= 240 and "IL" not in codes and geo.country_of("il") is None
    assert not any("إسرائيل" in c["ar"] or "israel" in c["en"].lower() for c in cs)
    assert geo.country_of("ps")["ar"] == "فلسطين" and geo.country_of("SY")["ar"] == "سوريا"
    ps = geo.regions("PS")
    names = {r["ar"] for r in ps}
    assert {"القدس", "غزة", "نابلس", "الخليل", "رفح", "الداخل الفلسطيني (48)"} <= names
    assert "حيفا" in {a["ar"] for r in ps if r["id"] == "PS.48" for a in r["areas"]}
    assert geo.regions("IL") == []
    ye = geo.regions("YE")
    assert len(ye) == 22 and sum(len(r["areas"]) for r in ye) >= 330
    # every Yemeni governorate and district has its Arabic name
    assert all(not any("a" <= ch.lower() <= "z" for ch in x["ar"]) for r in ye for x in [r, *r["areas"]])
    # every country opens, and none is empty
    for c in cs:
        assert geo.regions(c["code"]), c["code"]


async def _placed(s, region="YE.25", n=2, **kw):
    from app.domain.services.partners import geo, leads
    p = await _partner(s, **kw)
    r = geo.region_of("YE", region)
    await leads.set_location(s, p, "ye", region, [a["id"] for a in r["areas"][:n]])
    return p, r


async def test_location_many_areas_and_the_area_filter(pg):  # noqa: F811
    from app.domain.entities.partner_entities import Partner
    from app.domain.services.partners import core, geo, leads
    async with S(pg)() as s:
        a, taiz = await _placed(s, n=3)
        b, _ = await _placed(s, n=1)
        c, _ = await _placed(s, region="YE.02", n=2)
        loc = await leads.location_of(s, a)
        assert loc["country"]["code"] == "YE" and loc["region"]["ar"] == "تعز" and len(loc["areas"]) == 3
        with pytest.raises(core.PartnerError):                       # an area is required when the governorate has areas
            await leads.set_location(s, a, "YE", "YE.25", [])
        with pytest.raises(core.PartnerError):
            await leads.set_location(s, a, "IL", "IL.01", ["1"])
        with pytest.raises(core.PartnerError):
            await leads.set_location(s, a, "YE", "SA.10", ["1"])

        async def who(**kw):
            return {x for (x,) in (await s.execute(select(Partner.id).where(*leads.in_area(**kw)))).all()}
        assert await who(country="YE") == {a.id, b.id, c.id}
        assert await who(country="YE", region_id="YE.25") == {a.id, b.id}
        assert await who(area_id=taiz["areas"][2]["id"]) == {a.id}
        assert await who(text="عدن") == {c.id}
        assert await who(text=taiz["areas"][0]["ar"]) >= {a.id, b.id}
        assert await who(text="اليمن") == {a.id, b.id, c.id}
        # a later change is only a request: the place stays until the administration approves
        req = await leads.set_location(s, a, "YE", "YE.02", [geo.region_of("YE", "YE.02")["areas"][0]["id"]])
        assert req["status"] == "pending" and await who(region_id="YE.25") == {a.id, b.id}
        await leads.decide_location_request(s, req["id"], approve=True, note=None, actor="الإدارة")
        assert await who(region_id="YE.25") == {b.id}


async def test_request_accept_transfer_fail_and_notes(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerNotification
    from app.domain.services.partners import core, leads
    async with S(pg)() as s:
        a, taiz = await _placed(s, n=2)
        b, _ = await _placed(s, n=1)                 # same first area
        far, _ = await _placed(s, region="YE.02")
        area = taiz["areas"][0]
        kw = dict(merchant_name="  محل  النور ", merchant_phone="+967 771 234 567", country="YE", region_id="YE.25",
                  area_id=area["id"], address_note="جوار الجامع", system="both", idem_key="k-1", actor="الإدارة")
        lead = await leads.create(s, a, **kw)
        assert (await leads.create(s, a, **kw)).id == lead.id          # same key: once
        assert lead.ref_no.startswith("AR") and lead.status == "new" and lead.merchant_name == "محل النور"
        assert lead.merchant_phone == "+967771234567"
        with pytest.raises(core.PartnerError):
            await leads.create(s, a, **{**kw, "idem_key": "k-2", "region_id": "YE.99"})
        v = (await leads.views(s, [lead], viewer=a.id))[0]
        assert v["status"] == "new" and "تعز" in v["address_ar"] and area["ar"] in v["address_ar"] and v["system_ar"] == "جوال وكمبيوتر"
        with pytest.raises(core.PartnerError):                         # nothing before accepting
            await leads.finish(s, a, lead, "done", None)
        with pytest.raises(core.PartnerError):                         # not his request
            await leads.mine(s, b, str(lead.id))

        # rejected → the marketers of the same area, never the far one
        cand = await leads.candidates(s, a, lead)
        assert [c["id"] for c in cand] == [str(b.id)] and cand[0]["same_area"] is True
        with pytest.raises(core.PartnerError):
            await leads.transfer(s, a, lead, str(far.id))
        with pytest.raises(core.PartnerError):                         # someone covers the area: not back to the admin
            await leads.give_back(s, a, lead, None)
        await leads.transfer(s, a, lead, str(b.id))
        await s.flush()
        assert lead.partner_id == b.id and lead.status == "new" and lead.transfers == 1
        mine_a = (await leads.views(s, [await leads.mine(s, a, str(lead.id), holder=False)], viewer=a.id))[0]
        assert mine_a["status"] == "transferred" and mine_a["to_partner"]["id"] == str(b.id)
        mine_b = (await leads.views(s, [lead], viewer=b.id))[0]
        assert mine_b["transferred_to_me"] is True and mine_b["from_partner"]["id"] == str(a.id)
        with pytest.raises(core.PartnerError):                         # he passed it: he cannot act on it any more
            await leads.mine(s, a, str(lead.id))
        # the one who passed it is never offered again → it goes back to the administration
        assert await leads.candidates(s, b, lead) == []
        kinds = (await s.execute(select(PartnerNotification.kind).where(PartnerNotification.partner_id == b.id))).scalars().all()
        assert "lead_transfer" in kinds

        await leads.accept(s, b, lead)
        assert lead.status == "in_progress"
        with pytest.raises(core.PartnerError):
            await leads.finish(s, b, lead, "failed", " ")
        await leads.finish(s, b, lead, "failed", "التاجر لا يرد على الهاتف")
        assert lead.status == "failed" and lead.fail_reason == "التاجر لا يرد على الهاتف" and lead.note_seen_at is None
        admin = (await leads.views(s, [lead], admin=True))[0]
        assert admin["fail_reason"] and admin["partner"]["id"] == str(b.id) and admin["note_seen"] is False

        # a second request: done; a third with nobody else around: returned
        l2 = await leads.create(s, far, **{**kw, "idem_key": "k-3", "region_id": "YE.02", "area_id": None})
        await leads.accept(s, far, l2)
        await leads.finish(s, far, l2, "done", None)
        assert l2.status == "done" and l2.fail_reason is None
        l3 = await leads.create(s, far, **{**kw, "idem_key": "k-4", "region_id": "YE.02", "area_id": None})
        await leads.give_back(s, far, l3, None)
        assert l3.status == "returned" and l3.fail_reason
        assert await leads.counts(s, far.id) == {"new": 0, "in_progress": 0}


async def test_deduction_goes_below_zero_and_is_covered_first(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerNotification
    from app.domain.services.partners import core
    async with S(pg)() as s:
        p = await _partner(s)
        cur = "YER"
        await core.ensure_wallet(s, p.id, cur)
        with pytest.raises(core.PartnerError):
            await core.deduct(s, p, amount=5, currency="ZZZ", reason=None, idem_key="d-0")
        with pytest.raises(core.PartnerError):
            await core.deduct(s, p, amount=0, currency=cur, reason=None, idem_key="d-0")
        row = await core.deduct(s, p, amount="30", currency=cur, reason="سلفة", idem_key="d-1", actor="الإدارة")
        again = await core.deduct(s, p, amount="30", currency=cur, reason="سلفة", idem_key="d-1")
        assert row.id == again.id and row.amount == Decimal("-30") and row.note == "سلفة"

        def avail(b):
            return Decimal(str(next(c["available"] for c in b["currencies"] if c["currency"] == cur)))
        assert avail(await core.balances(s, p.id)) == Decimal("-30")          # a debt
        note = (await s.execute(select(PartnerNotification).where(
            PartnerNotification.partner_id == p.id, PartnerNotification.kind == "deduction"))).scalars().one()
        assert "مديونية" in note.body
        # money that comes in covers the debt first
        await core.give_gift(s, p, amount="50", currency=cur, message=None, idem_key="g-1")
        assert avail(await core.balances(s, p.id)) == Decimal("20")
