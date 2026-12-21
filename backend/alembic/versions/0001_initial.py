"""All tables of the first version"""

from alembic import op

revision = "0001"
down_revision = None
branch_labels = None
depends_on = None

BASE = """
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
"""


def upgrade() -> None:
    op.execute("CREATE SEQUENCE order_no_seq START 1001")
    op.execute("CREATE SEQUENCE bill_no_seq START 1001")
    op.execute(f"""
        CREATE TABLE users ({BASE},
            username TEXT NOT NULL UNIQUE CHECK (username = lower(username)),
            password_hash TEXT NOT NULL,
            role TEXT NOT NULL CHECK (role IN ('admin', 'shop')),
            shop_name TEXT NOT NULL DEFAULT '',
            owner_name TEXT NOT NULL DEFAULT '',
            phone TEXT NOT NULL DEFAULT '',
            address TEXT NOT NULL DEFAULT '',
            is_active BOOLEAN NOT NULL DEFAULT true
        )
    """)
    op.execute(f"""
        CREATE TABLE sessions ({BASE},
            user_id UUID NOT NULL REFERENCES users,
            token_hash TEXT NOT NULL UNIQUE,
            expires_at TIMESTAMPTZ NOT NULL,
            last_used_at TIMESTAMPTZ NOT NULL DEFAULT now()
        )
    """)
    op.execute(f"""
        CREATE TABLE device_tokens ({BASE},
            user_id UUID NOT NULL REFERENCES users,
            token TEXT NOT NULL UNIQUE,
            updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
        )
    """)
    op.execute(f"""
        CREATE TABLE products ({BASE},
            name TEXT NOT NULL,
            size_value NUMERIC(12, 2) NOT NULL CHECK (size_value > 0),
            size_unit TEXT NOT NULL CHECK (size_unit IN ('g', 'kg', 'ml', 'l')),
            photo_path TEXT,
            shop_price NUMERIC(12, 2) NOT NULL CHECK (shop_price > 0),
            mrp NUMERIC(12, 2) NOT NULL CHECK (mrp > 0),
            stock_qty INTEGER NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
            is_active BOOLEAN NOT NULL DEFAULT true
        )
    """)
    op.execute(f"""
        CREATE TABLE orders ({BASE},
            order_no BIGINT NOT NULL UNIQUE DEFAULT nextval('order_no_seq'),
            shop_id UUID NOT NULL REFERENCES users,
            status TEXT NOT NULL DEFAULT 'pending'
                CHECK (status IN ('pending', 'delivered', 'cancelled')),
            note TEXT NOT NULL DEFAULT '',
            client_request_id UUID NOT NULL,
            delivered_at TIMESTAMPTZ,
            cancelled_at TIMESTAMPTZ,
            UNIQUE (shop_id, client_request_id)
        )
    """)
    op.execute(f"""
        CREATE TABLE order_items ({BASE},
            order_id UUID NOT NULL REFERENCES orders,
            product_id UUID NOT NULL REFERENCES products,
            name TEXT NOT NULL,
            size_text TEXT NOT NULL,
            unit_price NUMERIC(12, 2) NOT NULL,
            mrp NUMERIC(12, 2) NOT NULL,
            qty_ordered INTEGER NOT NULL CHECK (qty_ordered > 0),
            qty_delivered INTEGER CHECK (qty_delivered BETWEEN 0 AND qty_ordered),
            UNIQUE (order_id, product_id)
        )
    """)
    op.execute(f"""
        CREATE TABLE stock_movements ({BASE},
            product_id UUID NOT NULL REFERENCES products,
            change INTEGER NOT NULL CHECK (change <> 0),
            reason TEXT NOT NULL
                CHECK (reason IN ('initial', 'adjust', 'order', 'cancel', 'short_return')),
            order_id UUID REFERENCES orders,
            user_id UUID NOT NULL REFERENCES users
        )
    """)
    op.execute(f"""
        CREATE TABLE bills ({BASE},
            bill_no BIGINT NOT NULL UNIQUE DEFAULT nextval('bill_no_seq'),
            shop_id UUID NOT NULL REFERENCES users,
            order_id UUID UNIQUE REFERENCES orders,
            kind TEXT NOT NULL CHECK (kind IN ('order', 'opening')),
            total NUMERIC(12, 2) NOT NULL CHECK (total > 0),
            issued_at TIMESTAMPTZ NOT NULL DEFAULT now(),
            CHECK ((kind = 'order') = (order_id IS NOT NULL))
        )
    """)
    op.execute(f"""
        CREATE TABLE payments ({BASE},
            shop_id UUID NOT NULL REFERENCES users,
            amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
            kind TEXT NOT NULL CHECK (kind IN ('account', 'bill')),
            note TEXT NOT NULL DEFAULT '',
            paid_at TIMESTAMPTZ NOT NULL,
            created_by UUID NOT NULL REFERENCES users,
            client_request_id UUID NOT NULL,
            voided_at TIMESTAMPTZ,
            void_reason TEXT,
            UNIQUE (shop_id, client_request_id)
        )
    """)
    op.execute(f"""
        CREATE TABLE payment_allocations ({BASE},
            payment_id UUID NOT NULL REFERENCES payments,
            bill_id UUID NOT NULL REFERENCES bills,
            amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
            UNIQUE (payment_id, bill_id)
        )
    """)
    for table, column in (
        ("sessions", "user_id"),
        ("device_tokens", "user_id"),
        ("orders", "shop_id"),
        ("orders", "status"),
        ("order_items", "product_id"),
        ("stock_movements", "product_id"),
        ("bills", "shop_id"),
        ("payments", "shop_id"),
        ("payment_allocations", "bill_id"),
    ):
        op.create_index(f"ix_{table}_{column}", table, [column])


def downgrade() -> None:
    op.execute("""
        DROP TABLE payment_allocations, payments, bills, stock_movements, order_items,
            orders, products, device_tokens, sessions, users
    """)
    op.execute("DROP SEQUENCE order_no_seq, bill_no_seq")
