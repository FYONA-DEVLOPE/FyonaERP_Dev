"""FYONA Partners schema installer (new tables only, idempotent).

Called at the end of ``auth2_schema.install`` — which both ``init_db`` and
the QA/production lab's schema hook run — so every server gets the tables
without touching an existing one. Migration 131 creates the same tables for
Alembic-managed databases.
"""


async def install(engine) -> None:
    from app.domain.entities import partner_entities as m

    async with engine.begin() as conn:
        for model in m.ALL_TABLES:
            await conn.run_sync(lambda c, t=model.__table__: t.create(c, checkfirst=True))
        from sqlalchemy import text
        for name, ddl in m.PARTNER_COLUMNS:
            await conn.execute(text(f"ALTER TABLE partners ADD COLUMN IF NOT EXISTS {name} {ddl}"))
        for name, ddl in m.REFERRAL_COLUMNS:
            await conn.execute(text(f"ALTER TABLE partner_referrals ADD COLUMN IF NOT EXISTS {name} {ddl}"))
        for name, ddl in m.POST_COLUMNS:
            await conn.execute(text(f"ALTER TABLE partner_posts ADD COLUMN IF NOT EXISTS {name} {ddl}"))
        for name, ddl in m.COMMENT_COLUMNS:
            await conn.execute(text(f"ALTER TABLE partner_post_comments ADD COLUMN IF NOT EXISTS {name} {ddl}"))
        for ddl in m.INDEXES:
            await conn.execute(text(ddl))
        for sql in m.BACKFILLS:
            await conn.execute(text(sql))
