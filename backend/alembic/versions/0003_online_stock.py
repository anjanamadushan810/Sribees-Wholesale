"""Products and stock that come from Sribees Online"""

from alembic import op

revision = "0003"
down_revision = "0002"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        ALTER TABLE products
            ADD COLUMN online_key TEXT UNIQUE,
            ADD COLUMN online_photo_url TEXT,
            ALTER COLUMN size_value DROP NOT NULL,
            ALTER COLUMN size_unit DROP NOT NULL,
            ADD CONSTRAINT products_size_check CHECK ((size_value IS NULL) = (size_unit IS NULL))
    """)
    op.execute("""
        ALTER TABLE stock_movements
            ALTER COLUMN user_id DROP NOT NULL,
            DROP CONSTRAINT stock_movements_reason_check,
            ADD CONSTRAINT stock_movements_reason_check CHECK (reason IN
                ('initial', 'adjust', 'order', 'cancel', 'short_return', 'online')),
            ADD CONSTRAINT stock_movements_user_check
                CHECK ((reason = 'online') = (user_id IS NULL))
    """)
    op.execute("""
        CREATE TABLE online_holds (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
            status TEXT NOT NULL CHECK (status IN ('taking', 'taken', 'returning', 'returned')),
            give_back JSONB
        )
    """)
    op.execute("CREATE INDEX ix_online_holds_status ON online_holds (status)")


def downgrade() -> None:
    op.execute("DROP TABLE online_holds")
    op.execute("DELETE FROM stock_movements WHERE user_id IS NULL")
    op.execute("""
        ALTER TABLE stock_movements
            DROP CONSTRAINT stock_movements_user_check,
            DROP CONSTRAINT stock_movements_reason_check,
            ADD CONSTRAINT stock_movements_reason_check CHECK (reason IN
                ('initial', 'adjust', 'order', 'cancel', 'short_return')),
            ALTER COLUMN user_id SET NOT NULL
    """)
    op.execute("UPDATE products SET size_value = 1, size_unit = 'g' WHERE size_value IS NULL")
    op.execute("""
        ALTER TABLE products
            DROP CONSTRAINT products_size_check,
            ALTER COLUMN size_value SET NOT NULL,
            ALTER COLUMN size_unit SET NOT NULL,
            DROP COLUMN online_photo_url,
            DROP COLUMN online_key
    """)
