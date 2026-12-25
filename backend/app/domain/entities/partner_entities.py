"""FYONA Partners (marketers) — new, additive tables only (owner 16-12-2026).

Nothing here changes an existing table: dropping the marketers idea is
`DROP TABLE partner_*` and removing the hooks; every existing feature keeps
working without these rows.

Money rules
* A commission is kept in the currency the customer paid (never converted).
* The ledger is append-only. Available balance per currency =
  SUM(partner_ledger.amount) for that partner and currency:
    commission (+)  reversal (-)  payout_hold (-)  payout_release (+)
  A payout that is paid keeps its hold (the money left); a rejected payout
  gets a release of exactly what was held.
* Every ledger row has a unique `idem_key`, so a retried or concurrent hook
  can never credit, reverse, hold or release twice.
* One marketing operation per real payment: UNIQUE(source, source_ref).
"""
import uuid
from datetime import datetime, timezone

from sqlalchemy import (Boolean, Column, Date, DateTime, ForeignKey, Index, Integer, Numeric, String,
                        Text, UniqueConstraint)
from sqlalchemy.dialects.postgresql import UUID as PG_UUID

from app.core.database import Base


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


MONEY = Numeric(20, 4)


class Partner(Base):
    __tablename__ = "partners"

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    full_name = Column(String(120), nullable=False)
    phone_e164 = Column(String(20), nullable=False, unique=True)
    password_hash = Column(String(255), nullable=False)
    # pending → approved | rejected ; approved ↔ suspended
    status = Column(String(20), nullable=False, default="pending", index=True)
    # Permanent marketing code, given once on the first approval, never reused.
    code = Column(String(16), unique=True, nullable=True)
    reject_reason = Column(Text)
    suspend_reason = Column(Text)
    locale = Column(String(8), default="ar")
    # Bumped on password reset / suspension: older tokens stop working.
    token_version = Column(Integer, nullable=False, default=1)
    decided_by = Column(String(120))
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    approved_at = Column(DateTime(timezone=True))
    decided_at = Column(DateTime(timezone=True))
    last_seen_at = Column(DateTime(timezone=True))
    # One receiving bank per marketer (owner 16-12b): chosen on the sign-up
    # form (Jaib or Al-Kuraimi), changed only by the administration.
    payout_method = Column(String(32))
    payout_account_no = Column(String(64))
    payout_holder = Column(String(120))
    # The one currency the marketer reads his totals (net profit…) in.
    display_currency = Column(String(10), nullable=False, default="USD")
    # Payout limit of this marketer in USD (None = the programme's default).
    min_payout_usd = Column(Numeric(20, 2))
    # This marketer's commission percent (None = the programme's rate):
    # one for phone subscriptions, one for computer subscriptions.
    rate_mobile = Column(Numeric(7, 3))
    rate_desktop = Column(Numeric(7, 3))
    # Owner 17-12: the bank is typed by the administration on approval
    # (payout_method = "bank"); the agreement has an end date, and the
    # contract reminders already sent are kept as JSON {"30": iso, …}.
    bank_name = Column(String(120))
    agreement_expires_on = Column(Date)
    contract_alerts = Column(Text)
    # Teams (owner 21-12): the marketer whose number this one typed when he
    # signed up. Once approved he counts in that marketer's team. The team
    # leader decides how much of each commission the member keeps (percent,
    # None = all of it), one figure for phone and one for computer; the rest
    # goes to the leader with every approved operation.
    sponsor_id = Column(PG_UUID(as_uuid=True), index=True)
    team_keep_mobile = Column(Numeric(7, 3))
    team_keep_desktop = Column(Numeric(7, 3))
    team_joined_at = Column(DateTime(timezone=True))
    # Where he works (owner 21-12b): country → governorate; the areas he
    # prefers inside it are rows of partner_areas. Names are kept beside the
    # ids so lists and filters never need the geography files.
    geo_country = Column(String(2), index=True)
    geo_region = Column(String(24), index=True)
    geo_region_ar = Column(String(160))
    geo_region_en = Column(String(160))
    # The government document written in the online agreement.
    id_type = Column(String(40))
    id_number = Column(String(40))
    # Owner 22-12: «حذف المسوق نهائياً». The row stays for the money records
    # (status "deleted", hidden from every list), his phone is freed so he
    # can only come back by signing up from the start, and is kept here.
    deleted_at = Column(DateTime(timezone=True))
    # Owner 22-12c: Sara's «وقت التسويق» reminders go by the marketer's own
    # clock — minutes east of UTC as his app reports them — and the last
    # one sent («2026-12-22:8») so each goes once.
    tz_offset_min = Column(Integer)
    rush_sent = Column(String(16))
    # Owner 22-12b: the sign-up reaches the administration only when the
    # marketer has chosen his place and sent the agreement's two pages —
    # the moment his own screen says «قيد الانتظار».
    submitted_at = Column(DateTime(timezone=True))
    # Owner 24-12c: when he last opened «مركز الإدارة والمراقبة».
    centre_seen_at = Column(DateTime(timezone=True))
    deleted_phone = Column(String(20))
    deleted_by = Column(String(120))


class PartnerArea(Base):
    """One area the marketer covers inside his governorate (he may pick many)."""
    __tablename__ = "partner_areas"
    __table_args__ = (UniqueConstraint("partner_id", "area_id", name="uq_partner_area"),
                      Index("ix_partner_areas_area", "area_id"))

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    country = Column(String(2), nullable=False)
    region_id = Column(String(24), nullable=False, index=True)
    area_id = Column(String(24), nullable=False)
    name_ar = Column(String(160), nullable=False)
    name_en = Column(String(160), nullable=False)


class PartnerLocationRequest(Base):
    """A marketer asking to change where he works (owner 22-12).

    The first choice is his own; any later change waits here for the
    administration: pending → approved (applied) | rejected (with a note).
    One open request per marketer: a new one replaces it."""
    __tablename__ = "partner_location_requests"
    __table_args__ = (Index("ix_partner_location_requests_status", "status", "created_at"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    country = Column(String(2), nullable=False)
    region_id = Column(String(24), nullable=False)
    region_ar = Column(String(160))
    region_en = Column(String(160))
    areas = Column(Text, nullable=False, default="[]")            # JSON [{id, ar, en}]
    status = Column(String(16), nullable=False, default="pending")
    note = Column(Text)
    decided_by = Column(String(120))
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    decided_at = Column(DateTime(timezone=True))


class PartnerLead(Base):
    """«طلب تفعيل نظام جديد»: a merchant the administration sends to a marketer.

    new → in_progress (accepted) → done | failed (with the reason)
    new / in_progress → transferred to another marketer of the same area
    (the request then belongs to him, status new again), or returned to the
    administration when no other marketer covers the area."""
    __tablename__ = "partner_leads"
    __table_args__ = (Index("ix_partner_leads_partner_status", "partner_id", "status"),
                      Index("ix_partner_leads_created", "created_at"))

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    ref_no = Column(String(16), nullable=False, unique=True)          # AR-12345678
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="RESTRICT"), nullable=False)
    merchant_name = Column(String(160), nullable=False)
    merchant_phone = Column(String(32), nullable=False)
    country = Column(String(2), nullable=False)
    region_id = Column(String(24), nullable=False)
    area_id = Column(String(24))
    country_ar = Column(String(120))
    country_en = Column(String(120))
    region_ar = Column(String(160))
    region_en = Column(String(160))
    area_ar = Column(String(160))
    area_en = Column(String(160))
    address_note = Column(String(300))
    system = Column(String(10))                    # mobile | desktop | both | None
    status = Column(String(16), nullable=False, default="new")   # new|in_progress|done|failed|returned
    fail_reason = Column(Text)
    # The marketer who passed it on (shown to the one who received it).
    from_partner_id = Column(PG_UUID(as_uuid=True))
    transfers = Column(Integer, nullable=False, default=0)
    note_seen_at = Column(DateTime(timezone=True))     # the administration read the failure note
    created_by = Column(String(120))
    idem_key = Column(String(80), unique=True)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at = Column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)
    decided_at = Column(DateTime(timezone=True))


class PartnerLeadEvent(Base):
    """History of a request: sent, accepted, transferred (from → to), done, failed."""
    __tablename__ = "partner_lead_events"

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    lead_id = Column(PG_UUID(as_uuid=True), ForeignKey("partner_leads.id", ondelete="CASCADE"),
                     nullable=False, index=True)
    partner_id = Column(PG_UUID(as_uuid=True), index=True)   # who acted (None = the administration)
    to_partner_id = Column(PG_UUID(as_uuid=True))
    action = Column(String(16), nullable=False)    # sent|accepted|transferred|returned|done|failed
    note = Column(Text)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)


class PartnerDocument(Base):
    """The signed agreement: two pictures uploaded by the marketer while his
    sign-up waits; kept for the administration (files in partner_private)."""
    __tablename__ = "partner_documents"
    __table_args__ = (UniqueConstraint("partner_id", "slot", name="uq_partner_document_slot"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    slot = Column(Integer, nullable=False)          # 1 | 2 = the agreement's two pages, 3 = the identity document
    file_name = Column(String(120), nullable=False)
    mime = Column(String(40), nullable=False)
    size = Column(Integer, nullable=False)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)


class PartnerDevice(Base):
    __tablename__ = "partner_devices"

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    token = Column(String(512), nullable=False, unique=True)
    platform = Column(String(16))
    created_at = Column(DateTime(timezone=True), default=utcnow)
    updated_at = Column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class PartnerReferral(Base):
    """One marketing operation = one real subscription payment with a code."""
    __tablename__ = "partner_referrals"
    __table_args__ = (
        UniqueConstraint("source", "source_ref", name="uq_partner_referrals_source"),
        Index("ix_partner_referrals_partner_status", "partner_id", "status"),
        Index("ix_partner_referrals_created", "created_at"),
    )

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    ref_no = Column(String(16), nullable=False, unique=True)          # MK-12345678
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="RESTRICT"),
                        nullable=False)
    organization_id = Column(PG_UUID(as_uuid=True), nullable=True, index=True)
    user_id = Column(PG_UUID(as_uuid=True), nullable=True)
    customer_name = Column(String(160))
    customer_phone = Column(String(24))                                # masked
    product = Column(String(10), nullable=False)                      # mobile | desktop
    plan_key = Column(String(20), nullable=False)                     # personal|business|premium|desktop
    period = Column(String(10), default="yearly")
    # bank_transfer | stripe | apple | desktop_bank | desktop_stripe
    source = Column(String(20), nullable=False)
    source_ref = Column(String(255), nullable=False)
    amount = Column(MONEY)
    currency = Column(String(10))
    rate_percent = Column(Numeric(7, 3), nullable=False, default=0)
    commission = Column(MONEY)
    # awaiting_payment (card not paid yet: never shown) | pending_review |
    # approved | rejected | refunded
    status = Column(String(20), nullable=False, default="pending_review")
    reject_reason = Column(Text)
    # Teams: what the member's leader received from this commission (kept
    # with the operation so a refund takes back exactly the same).
    team_leader_id = Column(PG_UUID(as_uuid=True), index=True)
    team_keep_percent = Column(Numeric(7, 3))
    team_cut = Column(MONEY)
    decided_by = Column(String(120))
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    decided_at = Column(DateTime(timezone=True))
    updated_at = Column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class PartnerLedger(Base):
    __tablename__ = "partner_ledger"
    __table_args__ = (Index("ix_partner_ledger_partner_cur", "partner_id", "currency"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="RESTRICT"),
                        nullable=False)
    # commission|reversal|payout_hold|payout_release|gift|deduction|team_cut|team_cut_back|team_share|team_share_back
    entry_type = Column(String(20), nullable=False)
    amount = Column(MONEY, nullable=False)           # signed
    currency = Column(String(10), nullable=False)
    referral_id = Column(PG_UUID(as_uuid=True), nullable=True)
    payout_id = Column(PG_UUID(as_uuid=True), nullable=True)
    idem_key = Column(String(160), nullable=False, unique=True)
    note = Column(Text)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)


class PartnerAccount(Base):
    """Where the marketer receives money (bank, wallet, money transfer)."""
    __tablename__ = "partner_accounts"

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    method = Column(String(32), nullable=False)       # id from the admin's payout methods
    provider_name = Column(String(120), nullable=False)  # bank / wallet name
    holder_name = Column(String(120), nullable=False)
    account_no = Column(String(64), nullable=False)   # account or phone number
    is_default = Column(Boolean, nullable=False, default=False)
    deleted = Column(Boolean, nullable=False, default=False)
    created_at = Column(DateTime(timezone=True), default=utcnow)


class PartnerPayout(Base):
    __tablename__ = "partner_payouts"
    __table_args__ = (
        UniqueConstraint("partner_id", "idem_key", name="uq_partner_payouts_idem"),
        Index("ix_partner_payouts_status", "status"),
    )

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    ref_no = Column(String(16), nullable=False, unique=True)           # PO-12345678
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="RESTRICT"),
                        nullable=False, index=True)
    amount_usd = Column(Numeric(20, 2), nullable=False)
    lines = Column(Text, nullable=False)       # JSON [{currency, amount, usd_rate, usd}]
    account = Column(Text, nullable=False)     # JSON snapshot of the receiving account
    status = Column(String(20), nullable=False, default="requested")  # requested|approved|rejected|paid
    reject_reason = Column(Text)
    receipt_path = Column(String(255))
    admin_note = Column(Text)
    idem_key = Column(String(80), nullable=False)
    decided_by = Column(String(120))
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    decided_at = Column(DateTime(timezone=True))
    paid_at = Column(DateTime(timezone=True))


class PartnerNotification(Base):
    __tablename__ = "partner_notifications"
    __table_args__ = (Index("ix_partner_notifications_partner", "partner_id", "created_at"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False)
    kind = Column(String(32), nullable=False)
    title = Column(String(200), nullable=False)
    body = Column(Text, nullable=False)
    data = Column(Text)                         # JSON (ref_no, payout id …)
    read_at = Column(DateTime(timezone=True))
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)


class PartnerSetting(Base):
    __tablename__ = "partner_settings"

    key = Column(String(40), primary_key=True)
    value = Column(Text, nullable=False)        # JSON
    updated_at = Column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)
    updated_by = Column(String(120))


class PartnerWallet(Base):
    """A currency the marketer holds in his bank (like the users app's
    currency cards). Added by him, or by itself when a commission arrives
    in a new currency. Balances still come from the ledger only."""
    __tablename__ = "partner_wallets"
    __table_args__ = (UniqueConstraint("partner_id", "currency", name="uq_partner_wallet_currency"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    currency = Column(String(10), nullable=False)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)


class TutorialSection(Base):
    """«الشروحات التعليمية» (owner 22-12c): a titled group of videos written
    by the administration. `audience` keeps the users' tutorials and the
    marketers' tutorials fully apart; `track` is the list it belongs to:
    personal · business_mobile · business_desktop · partners_app (marketers
    only)."""
    __tablename__ = "tutorial_sections"

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    audience = Column(String(12), nullable=False, index=True)      # users | partners
    track = Column(String(24), nullable=False, index=True)
    title_ar = Column(String(120), nullable=False)
    title_en = Column(String(120))
    position = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    created_by = Column(String(120))


class TutorialVideo(Base):
    """One video of a section. The film itself lives on YouTube (unlisted):
    nothing is stored on the server or inside the apps. `chapters` is JSON
    [{"t": seconds, "title_ar": …, "title_en": …}] — the parts a viewer can
    jump to."""
    __tablename__ = "tutorial_videos"

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    section_id = Column(PG_UUID(as_uuid=True), ForeignKey("tutorial_sections.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    title_ar = Column(String(160), nullable=False)
    title_en = Column(String(160))
    about_ar = Column(String(400))
    about_en = Column(String(400))
    youtube_id = Column(String(16), nullable=False)
    chapters = Column(Text)
    duration_sec = Column(Integer, nullable=False, default=0)
    position = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    created_by = Column(String(120))


class PartnerPost(Base):
    """«مركز الإدارة والمراقبة» (owner 24-12c): what the administration
    publishes to every marketer — a marketing plan, a promotion, an event,
    news, a workshop or an announcement — with its files and a discussion."""
    __tablename__ = "partner_posts"
    __table_args__ = (Index("ix_partner_posts_published", "published_at"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    kind = Column(String(20), nullable=False, default="announcement")
    title = Column(String(200), nullable=False)
    body = Column(Text, nullable=False, default="")
    files = Column(Text)                         # JSON [{id, kind, name, file, mime, size}]
    link = Column(String(500))                   # a video (or page) on the web
    comments_on = Column(Boolean, nullable=False, default=True)
    pinned = Column(Boolean, nullable=False, default=False)
    # Owner 25-12c, JSON: the template, what marketers may do under it, the
    # governorates it is for, its poll / offer / event … (services/partners/centre).
    options = Column(Text)
    created_by = Column(String(120))
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    # A draft (files still being attached) has no date and reaches nobody.
    published_at = Column(DateTime(timezone=True))
    deleted_at = Column(DateTime(timezone=True))


class PartnerPostComment(Base):
    __tablename__ = "partner_post_comments"
    __table_args__ = (Index("ix_partner_post_comments_post", "post_id", "created_at"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    post_id = Column(PG_UUID(as_uuid=True), ForeignKey("partner_posts.id", ondelete="CASCADE"), nullable=False)
    # None = the administration wrote it.
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"))
    author = Column(String(120), nullable=False)
    body = Column(Text, nullable=False)
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    deleted_at = Column(DateTime(timezone=True))
    reply_to = Column(PG_UUID(as_uuid=True))     # another message of the same discussion
    file = Column(Text)                          # JSON {id, kind, name, file, mime, size}
    edited_at = Column(DateTime(timezone=True))
    pinned = Column(Boolean, nullable=False, default=False)
    waiting = Column(Boolean, nullable=False, default=False)   # until the administration lets it in


class PartnerPostMark(Base):
    """What one marketer did on a post or a message: opened it, reacted,
    voted, confirmed, answered an invitation, finished a step, reported,
    silenced it — or was stopped from writing by the administration."""
    __tablename__ = "partner_post_marks"
    __table_args__ = (UniqueConstraint("target", "partner_id", "kind", "value", name="uq_partner_post_mark"),
                      Index("ix_partner_post_marks_post", "post_id", "kind"))

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    post_id = Column(PG_UUID(as_uuid=True), ForeignKey("partner_posts.id", ondelete="CASCADE"), nullable=False)
    target = Column(PG_UUID(as_uuid=True), nullable=False)     # the post itself or one of its messages
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"), nullable=False,
                        index=True)
    kind = Column(String(12), nullable=False)
    value = Column(String(24), nullable=False, default="")
    at = Column(DateTime(timezone=True), default=utcnow, nullable=False)


class PartnerBankRequest(Base):
    """A marketer asks to change his receiving bank (owner 24-12c). Nothing
    changes until the administration approves; a refusal may carry a reason."""
    __tablename__ = "partner_bank_requests"
    __table_args__ = (Index("ix_partner_bank_requests_status", "status", "created_at"),)

    id = Column(PG_UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    partner_id = Column(PG_UUID(as_uuid=True), ForeignKey("partners.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    holder = Column(String(120), nullable=False)        # «اسم المستلم»
    bank_name = Column(String(120), nullable=False)     # «اسم الحساب البنكي»
    account_no = Column(String(64), nullable=False)
    reason = Column(Text, nullable=False)
    old = Column(Text)                                  # JSON: the bank at the time of asking
    status = Column(String(20), nullable=False, default="pending")   # pending|approved|rejected
    note = Column(Text)                                 # the refusal's reason (optional)
    decided_by = Column(String(120))
    created_at = Column(DateTime(timezone=True), default=utcnow, nullable=False)
    decided_at = Column(DateTime(timezone=True))


ALL_TABLES = (Partner, PartnerDevice, PartnerReferral, PartnerLedger, PartnerAccount,
              PartnerPayout, PartnerNotification, PartnerSetting, PartnerWallet, PartnerDocument,
              PartnerArea, PartnerLead, PartnerLeadEvent, PartnerLocationRequest,
              TutorialSection, TutorialVideo, PartnerPost, PartnerPostComment, PartnerBankRequest,
              PartnerPostMark)

# Columns added after the first test build (16-12b): ``ADD COLUMN IF NOT
# EXISTS`` on servers whose tables already exist.
PARTNER_COLUMNS = (
    ("payout_method", "VARCHAR(32)"),
    ("payout_account_no", "VARCHAR(64)"),
    ("payout_holder", "VARCHAR(120)"),
    ("display_currency", "VARCHAR(10) NOT NULL DEFAULT 'USD'"),
    ("min_payout_usd", "NUMERIC(20, 2)"),
    ("rate_mobile", "NUMERIC(7, 3)"),
    ("rate_desktop", "NUMERIC(7, 3)"),
    ("bank_name", "VARCHAR(120)"),
    ("agreement_expires_on", "DATE"),
    ("contract_alerts", "TEXT"),
    ("sponsor_id", "UUID"),
    ("team_keep_mobile", "NUMERIC(7, 3)"),
    ("team_keep_desktop", "NUMERIC(7, 3)"),
    ("team_joined_at", "TIMESTAMPTZ"),
    ("geo_country", "VARCHAR(2)"),
    ("geo_region", "VARCHAR(24)"),
    ("geo_region_ar", "VARCHAR(160)"),
    ("geo_region_en", "VARCHAR(160)"),
    ("id_type", "VARCHAR(40)"),
    ("id_number", "VARCHAR(40)"),
    ("deleted_at", "TIMESTAMPTZ"),
    ("deleted_phone", "VARCHAR(20)"),
    ("deleted_by", "VARCHAR(120)"),
    ("submitted_at", "TIMESTAMPTZ"),
    ("tz_offset_min", "INTEGER"),
    ("rush_sent", "VARCHAR(16)"),
    ("centre_seen_at", "TIMESTAMPTZ"),
)
# Sign-ups from before `submitted_at`: decided ones, and waiting ones that
# had already sent everything, count as submitted when they were made.
BACKFILLS = (
    """UPDATE partners SET submitted_at = created_at WHERE submitted_at IS NULL AND (
         status <> 'pending' OR (geo_country IS NOT NULL AND id IN (
           SELECT partner_id FROM partner_documents WHERE slot IN (1, 2)
           GROUP BY partner_id HAVING count(*) >= 2)))""",
)
POST_COLUMNS = (("options", "TEXT"),)
COMMENT_COLUMNS = (
    ("reply_to", "UUID"),
    ("file", "TEXT"),
    ("edited_at", "TIMESTAMPTZ"),
    ("pinned", "BOOLEAN NOT NULL DEFAULT FALSE"),
    ("waiting", "BOOLEAN NOT NULL DEFAULT FALSE"),
)
REFERRAL_COLUMNS = (
    ("team_leader_id", "UUID"),
    ("team_keep_percent", "NUMERIC(7, 3)"),
    ("team_cut", "NUMERIC(20, 4)"),
)
INDEXES = (
    "CREATE INDEX IF NOT EXISTS ix_partners_sponsor_id ON partners (sponsor_id)",
    "CREATE INDEX IF NOT EXISTS ix_partner_referrals_team_leader_id ON partner_referrals (team_leader_id)",
    "CREATE INDEX IF NOT EXISTS ix_partners_geo_country ON partners (geo_country)",
    "CREATE INDEX IF NOT EXISTS ix_partners_geo_region ON partners (geo_region)",
)
