"""Request ids, so a repeated stock change or new product counts once"""

from alembic import op

revision = "0002"
down_revision = "0001"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("ALTER TABLE products ADD COLUMN client_request_id UUID UNIQUE")
    op.execute("""
        ALTER TABLE stock_movements
            ADD COLUMN client_request_id UUID,
            ADD UNIQUE (product_id, client_request_id)
    """)


def downgrade() -> None:
    op.execute("ALTER TABLE stock_movements DROP COLUMN client_request_id")
    op.execute("ALTER TABLE products DROP COLUMN client_request_id")
