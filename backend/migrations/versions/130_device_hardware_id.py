"""A device keeps its place when the app is installed again (owner, 13-12).

Revision ID: 130
Revises: 129
Create Date: 2026-12-13
"""
import sqlalchemy as sa
from alembic import op

revision = "130"
down_revision = "129"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("auth_devices", sa.Column("hardware_id", sa.String(64), nullable=True))
    op.create_index("ix_auth_devices_hardware_id", "auth_devices", ["hardware_id"])


def downgrade() -> None:
    op.drop_index("ix_auth_devices_hardware_id", table_name="auth_devices")
    op.drop_column("auth_devices", "hardware_id")
