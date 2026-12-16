"""FYONA Partners (marketers): new tables only (owner, 16-12).

Revision ID: 131
Revises: 130
Create Date: 2026-12-16
"""
from alembic import op

revision = "131"
down_revision = "130"
branch_labels = None
depends_on = None


def upgrade() -> None:
    from app.domain.entities import partner_entities as m

    bind = op.get_bind()
    for model in m.ALL_TABLES:
        model.__table__.create(bind, checkfirst=True)
    for name, ddl in m.PARTNER_COLUMNS:
        op.execute(f"ALTER TABLE partners ADD COLUMN IF NOT EXISTS {name} {ddl}")


def downgrade() -> None:
    from app.domain.entities import partner_entities as m

    bind = op.get_bind()
    for model in reversed(m.ALL_TABLES):
        model.__table__.drop(bind, checkfirst=True)
