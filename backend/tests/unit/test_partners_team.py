"""Marketers' teams (owner 21-12): joining by the leader's number, team
levels raising the leader's rate, the leader's share of every member
commission and its take-back, on real PostgreSQL (fixture socket only)."""
from decimal import Decimal

import pytest
from sqlalchemy import select

from test_partners_engine import S, _partner, _user, pg  # noqa: F401  (fixture)


async def _op(s, p, ref, *, product="mobile", plan="business", amount="100", cur="USD"):
    from app.domain.services.partners import core
    org, u = await _user(s, f"+9665{abs(hash(ref)) % 10**8:08d}")
    r = await core.record(s, p, core.Op(source="bank_transfer", source_ref=ref, product=product, plan_key=plan,
                                        amount=Decimal(amount), currency=cur), org_id=org.id, user_id=u.id)
    return r


def test_levels_are_cleaned_and_the_highest_reached_counts():
    from app.domain.services.partners import config, core
    cfg = config.merged({"team_tiers": [
        {"members": 10, "rate_mobile": 14, "rate_desktop": 28},
        {"members": 5, "rate_mobile": 12, "rate_desktop": 21},
        {"members": 5, "rate_mobile": 12.5, "rate_desktop": 21},      # same count: the last one wins
        {"members": 0, "rate_mobile": 50, "rate_desktop": 50},        # refused
        {"members": 7, "rate_mobile": 120, "rate_desktop": 5}, "x"]})  # refused
    assert [t["members"] for t in cfg["team_tiers"]] == [5, 10]
    assert config.tier_for(cfg, 4) is None and config.next_tier(cfg, 4)["members"] == 5
    assert config.tier_for(cfg, 9)["members"] == 5 and config.tier_for(cfg, 30)["members"] == 10
    assert config.next_tier(cfg, 10) is None
    assert core.rate_of(cfg, None, "mobile", "business") == Decimal("10")
    assert core.rate_of(cfg, None, "mobile", "business", 5) == Decimal("12.5")
    assert core.rate_of(cfg, None, "desktop", "desktop", 12) == Decimal("28")

    class P:   # a marketer whose own rate is already above the level: never lowered
        rate_mobile, rate_desktop = Decimal("20"), None
    assert core.rate_of(cfg, P, "mobile", "business", 10) == Decimal("20")
    assert core.rate_of(cfg, P, "desktop", "desktop", 10) == Decimal("28")


async def test_join_by_number_counts_after_approval_and_raises_the_leader(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerNotification
    from app.domain.services.partners import config, core, team
    async with S(pg)() as s:
        await config.save(s, {"team_tiers": [{"members": 2, "rate_mobile": 12, "rate_desktop": 21}]})
        leader = await _partner(s, phone="+967770001122")
        a = await _partner(s, approved=False)
        b = await _partner(s, approved=False)
        assert (await team.set_sponsor(s, a, leader.code.lower())).id == leader.id       # by code
        assert (await team.set_sponsor(s, b, "770 001 122")).id == leader.id             # by local number
        with pytest.raises(core.PartnerError):
            await team.set_sponsor(s, a, "FYNOPE99")
        with pytest.raises(core.PartnerError) as e:
            await team.set_sponsor(s, leader, leader.code)
        assert e.value.code == "sponsor_self"
        await s.flush()
        assert await core.team_size(s, leader.id) == 0          # waiting members do not count
        cfg = await config.load(s)
        assert await core.rate_for(s, cfg, leader, "mobile", "business") == Decimal("10")
        for m in (a, b):
            m.status = "approved"
            m.code = await core.new_code(s)
            await s.flush()
            await team.joined(s, m)
        assert await core.team_size(s, leader.id) == 2
        assert await core.rate_for(s, cfg, leader, "mobile", "business") == Decimal("12")
        assert await core.rate_for(s, cfg, leader, "desktop", "desktop") == Decimal("21")
        kinds = (await s.execute(select(PartnerNotification.kind).where(
            PartnerNotification.partner_id == leader.id).order_by(PartnerNotification.created_at))).scalars().all()
        assert kinds == ["team_joined", "team_joined", "team_level"]
        # A member's own operation is recorded at the leader's raised rate only for the leader.
        r = await _op(s, leader, "lead-1")
        assert r.rate_percent == Decimal("12")
        assert (await _op(s, a, "mem-1")).rate_percent == Decimal("10")
        # A loop is refused: the leader cannot be put under his own member.
        with pytest.raises(core.PartnerError):
            await team.set_sponsor(s, leader, a.code)
        view = await team.overview(s, leader)
        assert view["size"] == 2 and view["current_tier"] == 2 and view["rates"]["mobile"] == "12"
        assert [m["keep_mobile"] for m in view["members"]] == ["100", "100"]
        await s.rollback()


async def test_leader_share_moves_with_each_commission_and_comes_back_on_refund(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerLedger, PartnerNotification
    from app.domain.services.partners import core, team
    async with S(pg)() as s:
        leader = await _partner(s)
        m = await _partner(s)
        other = await _partner(s)
        m.sponsor_id = leader.id
        await s.flush()
        # Default: the member keeps everything.
        r0 = await _op(s, m, "t-0")
        await core.approve(s, r0)
        assert r0.team_cut is None and (await core.balances(s, leader.id))["usd"]["available"] == "0.00"
        # Only the leader of the member may change it.
        with pytest.raises(core.PartnerError):
            await team.set_keep(s, other, member_id=str(m.id), keep_mobile=50)
        with pytest.raises(core.PartnerError):
            await team.set_keep(s, leader, member_id=str(m.id), keep_mobile=101)
        await team.set_keep(s, leader, member_id=str(m.id), keep_mobile=Decimal("96"), keep_desktop=Decimal("90"))
        r1 = await _op(s, m, "t-1")                               # phone: 10 % of 100 = 10 → 4 % of it = 0.40
        b = await core.balances(s, m.id)
        assert b["usd"]["pending"] == "9.60"                      # what he will really receive
        await core.approve(s, r1)
        await core.approve(s, r1)                                 # double click
        assert (r1.commission, r1.team_cut, r1.team_leader_id) == (Decimal("10.00"), Decimal("0.40"), leader.id)
        r2 = await _op(s, m, "t-2", product="desktop", plan="desktop", amount="200")   # 20 → 10 % = 2.00
        await core.approve(s, r2)
        assert r2.team_cut == Decimal("2.00")
        bm, bl = await core.balances(s, m.id), await core.balances(s, leader.id)
        assert bm["usd"]["available"] == "37.60" and bm["usd"]["earned"] == "37.60"   # 10 + 9.60 + 18
        assert bl["usd"]["available"] == "2.40" and bl["usd"]["earned"] == "2.40"
        rows = (await s.execute(select(PartnerLedger.entry_type, PartnerLedger.amount).where(
            PartnerLedger.referral_id == r1.id).order_by(PartnerLedger.amount))).all()
        assert sorted((k, a) for k, a in rows) == [("commission", Decimal("10.0000")),
                                                    ("team_cut", Decimal("-0.4000")),
                                                    ("team_share", Decimal("0.4000"))]
        # Views: the member reads his net, the leader reads his share as a team operation.
        mine = core.referral_view(r1, viewer=m.id)
        theirs = core.referral_view(r1, viewer=leader.id)
        assert (mine["kind"], mine["commission"], mine["gross_commission"], mine["team_cut"]) == ("own", "9.60", "10.00", "0.40")
        assert (theirs["kind"], theirs["commission"], theirs["team_percent"]) == ("team", "0.40", "4")
        assert core.referral_view(r1, admin=True)["commission"] == "10.00"
        got = (await s.execute(select(PartnerNotification).where(
            PartnerNotification.partner_id == leader.id, PartnerNotification.kind == "team_share"))).scalars().all()
        assert len(got) == 2 and "عمولة من العضو" in got[0].body and r1.ref_no in got[0].body + got[1].body
        ov = await team.overview(s, leader)
        assert ov["members"][0]["earned"] == [{"currency": "USD", "amount": "2.40"}]
        assert (ov["members"][0]["keep_mobile"], ov["members"][0]["keep_desktop"]) == ("96", "90")
        # Refund: both sides return exactly what moved, once.
        await core.reject(s, r1, refunded=True)
        await core.reject(s, r1, refunded=True)
        bm, bl = await core.balances(s, m.id), await core.balances(s, leader.id)
        assert bm["usd"]["available"] == "28.00" and bl["usd"]["available"] == "2.00"
        # One figure for the whole team at once; 100 = no share any more.
        await team.set_keep(s, leader, member_id=None, keep_mobile=100, keep_desktop=100)
        r3 = await _op(s, m, "t-3")
        await core.approve(s, r3)
        assert r3.team_cut is None and (await core.balances(s, leader.id))["usd"]["available"] == "2.00"
        # A suspended leader takes nothing.
        await team.set_keep(s, leader, member_id=str(m.id), keep_mobile=50)
        leader.status = "suspended"
        await s.flush()
        r4 = await _op(s, m, "t-4")
        await core.approve(s, r4)
        assert r4.team_cut is None
        await s.rollback()
