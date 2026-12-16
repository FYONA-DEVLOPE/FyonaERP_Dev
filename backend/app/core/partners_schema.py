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
