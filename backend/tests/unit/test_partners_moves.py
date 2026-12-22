"""Owner 22-12: a marketer changes his area only with the administration's
approval, places are found from their first letters with or without hamza,
every quarter of a governorate is listed, and a marketer can be deleted for
good. On real PostgreSQL (fixture socket only)."""
import pytest
from sqlalchemy import select

from test_partners_engine import S, _partner, pg  # noqa: F401  (fixture)


def test_a_governorate_lists_all_its_places_a_page_at_a_time():
    from app.domain.services.partners import geo
    sanaa = geo.region_of("YE", "YE.26")
    assert sanaa["ar"] == "أمانة العاصمة" and len(sanaa["areas"]) == 10        # its districts, ids unchanged
    total = geo.areas_total("YE.26")
    assert total >= 150 and sanaa["places"] == total                             # not ten: its quarters too
    first, n = geo.areas("YE.26", limit=10)
    assert n == total and [a["id"] for a in first] == [a["id"] for a in sanaa["areas"]]   # districts read first
    page2, _ = geo.areas("YE.26", limit=10, offset=10)
    assert len(page2) == 10 and not {a["id"] for a in page2} & {a["id"] for a in first}
    # typed without hamza or «ة», from the first letters
    hits, n = geo.areas("YE.26", "حده")
    assert n >= 1 and hits[0]["ar"].startswith("حدة")
    assert geo.areas("YE.26", "zzzzqq")[1] == 0
    some = geo.areas("YE.26", limit=1, offset=total - 1)[0][0]
    assert geo.area_of(sanaa, some["id"])["ar"] == some["ar"]                    # any listed place can be chosen
    assert geo.area_of(sanaa, "nope") is None
    assert geo.areas("IL.01")[1] == 0 and geo.areas("../../etc")[1] == 0
    assert geo.fold("أمانة العاصمة") == geo.fold("امانه العاصمه")


async def test_first_choice_is_his_then_changes_wait_for_the_administration(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerNotification
    from app.domain.services.partners import core, geo, leads
    taiz, aden = geo.region_of("YE", "YE.25"), geo.region_of("YE", "YE.02")
    async with S(pg)() as s:
        p = await _partner(s)
        assert await leads.set_location(s, p, "YE", "YE.25", [taiz["areas"][0]["id"]]) is None
        assert (await leads.location_of(s, p))["region"]["id"] == "YE.25"
        with pytest.raises(core.PartnerError) as same:                 # nothing changed: no request
            await leads.set_location(s, p, "YE", "YE.25", [taiz["areas"][0]["id"]])
        assert same.value.code == "geo_same"
        r1 = await leads.set_location(s, p, "YE", "YE.02", [aden["areas"][0]["id"]])
        assert r1["status"] == "pending" and r1["region"]["ar"] == "عدن"
        assert (await leads.location_of(s, p))["region"]["id"] == "YE.25"          # not moved yet
        # a second request replaces the waiting one
        r2 = await leads.set_location(s, p, "YE", "YE.02", [a["id"] for a in aden["areas"][:2]])
        assert (await leads.location_request_of(s, p.id))["id"] == r2["id"] and len(r2["areas"]) == 2
        with pytest.raises(core.PartnerError):
            await leads.decide_location_request(s, r1["id"], approve=True, note=None, actor="x")   # replaced
        # refused: he stays, and reads the note
        await leads.decide_location_request(s, r2["id"], approve=False, note="  المنطقة  مغطاة ", actor="الإدارة")
        seen = await leads.location_request_of(s, p.id)
        assert seen["status"] == "rejected" and seen["note"] == "المنطقة مغطاة"
        assert (await leads.location_of(s, p))["region"]["id"] == "YE.25"
        with pytest.raises(core.PartnerError):
            await leads.decide_location_request(s, r2["id"], approve=True, note=None, actor="x")   # decided once
        # approved: the place and its areas change at that moment
        r3 = await leads.set_location(s, p, "YE", "YE.02", [a["id"] for a in aden["areas"][:2]])
        await leads.decide_location_request(s, r3["id"], approve=True, note=None, actor="الإدارة")
        loc = await leads.location_of(s, p)
        assert loc["region"]["id"] == "YE.02" and len(loc["areas"]) == 2
        assert await leads.location_request_of(s, p.id) is None
        kinds = [k for (k,) in (await s.execute(select(PartnerNotification.kind).where(
            PartnerNotification.partner_id == p.id))).all()]
        assert kinds.count("location_rejected") == 1 and kinds.count("location_approved") == 1


async def test_places_are_found_from_their_first_letters_without_hamza(pg):  # noqa: F811
    from app.domain.entities.partner_entities import Partner
    from app.domain.services.partners import geo, leads
    sanaa = geo.region_of("YE", "YE.26")
    async with S(pg)() as s:
        a = await _partner(s)
        b = await _partner(s)
        await leads.set_location(s, a, "YE", "YE.26", [sanaa["areas"][0]["id"]])
        await leads.set_location(s, b, "YE", "YE.25", [geo.region_of("YE", "YE.25")["areas"][0]["id"]])

        async def who(text):
            return {x for (x,) in (await s.execute(select(Partner.id).where(
                Partner.id.in_((a.id, b.id)), leads.place_like(text)))).all()}
        for typed in ("أمانة العاصمة", "امانه العاصمه", "اما", "امانه", "العاصمه"):
            assert await who(typed) == {a.id}, typed
        assert await who("تع") == {b.id} and await who("اليمن") == {a.id, b.id}
        assert await who(sanaa["areas"][0]["ar"][:3]) >= {a.id}


async def test_a_deleted_marketer_is_gone_and_must_sign_up_again(pg):  # noqa: F811
    from app.domain.entities.partner_entities import Partner, PartnerArea, PartnerLead, PartnerPayout
    from app.domain.services.partners import core, geo, leads
    taiz = geo.region_of("YE", "YE.25")
    async with S(pg)() as s:
        p = await _partner(s, phone="+967770001122")
        member = await _partner(s)
        member.sponsor_id = p.id
        await leads.set_location(s, p, "YE", "YE.25", [taiz["areas"][0]["id"]])
        lead = await leads.create(s, p, merchant_name="محل النور", merchant_phone="+967771234567", country="YE",
                                  region_id="YE.25", area_id=taiz["areas"][0]["id"], address_note=None,
                                  system="mobile", idem_key=None, actor="الإدارة")
        s.add(PartnerPayout(partner_id=p.id, ref_no="PO-DEL00001", amount_usd=10, status="requested",
                            idem_key="del-1", lines="[]", account="{}"))
        await s.flush()
        with pytest.raises(core.PartnerError) as held:                # money still on its way
            await core.delete_partner(s, p, actor="الإدارة")
        assert held.value.code == "partner_open_payout" and p.status == "approved"
        (await s.execute(select(PartnerPayout).where(PartnerPayout.partner_id == p.id))).scalar_one().status = "rejected"
        await s.flush()
        tv = p.token_version
        await core.delete_partner(s, p, actor="الإدارة")
        await s.refresh(member)
        assert p.status == "deleted" and p.deleted_phone == "+967770001122" and p.phone_e164.startswith("!")
        assert p.token_version == tv + 1 and p.geo_country is None and member.sponsor_id is None
        assert (await s.execute(select(PartnerArea).where(PartnerArea.partner_id == p.id))).first() is None
        back = (await s.execute(select(PartnerLead).where(PartnerLead.id == lead.id))).scalar_one()
        assert back.status == "returned" and back.note_seen_at is None          # the merchant returns to the administration
        with pytest.raises(core.PartnerError):
            await core.resolve_code(s, p.code)                                   # his code stops working
        # the same number signs up from the start: a new account, a new agreement
        again = await _partner(s, phone="+967770001122", approved=False)
        assert again.id != p.id and again.status == "pending"
        alive = {x for (x,) in (await s.execute(select(Partner.id).where(
            Partner.id.in_((p.id, again.id)), Partner.status != "deleted"))).all()}
        assert alive == {again.id}
