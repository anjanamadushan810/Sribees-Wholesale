"""An independent check of the books.

It reads the tables with plain SQL and does its own arithmetic, so a mistake in
the app's own formulas cannot hide itself. Every query lists what is wrong.
"""

from decimal import Decimal

from sqlalchemy import text

from app.core.db import engine
from tests.conftest import Api

WRONG = {
    "stock differs from its history": """
        SELECT p.name FROM products p LEFT JOIN stock_movements m ON m.product_id = p.id
        GROUP BY p.id HAVING p.stock_qty <> coalesce(sum(m.change), 0)""",
    "stock below zero": "SELECT name FROM products WHERE stock_qty < 0",
    "an order took a different quantity than it holds": """
        SELECT o.order_no FROM orders o JOIN order_items i ON i.order_id = o.id
        LEFT JOIN stock_movements m ON m.order_id = o.id AND m.product_id = i.product_id
        GROUP BY o.id, i.id
        HAVING CASE o.status
            WHEN 'cancelled' THEN coalesce(sum(m.change), 0) <> 0
            WHEN 'pending' THEN coalesce(sum(m.change), 0) <> -i.qty_ordered
            ELSE coalesce(sum(m.change), 0) NOT IN (-i.qty_ordered, -i.qty_delivered) END""",
    "bill differs from the delivered goods": """
        SELECT b.bill_no FROM bills b JOIN order_items i ON i.order_id = b.order_id
        GROUP BY b.id HAVING b.total <> sum(i.unit_price * i.qty_delivered)""",
    "delivered without a bill, or a bill without a delivery": """
        SELECT o.order_no FROM orders o LEFT JOIN bills b ON b.order_id = o.id
        WHERE (o.status = 'delivered') <> (b.id IS NOT NULL)""",
    "bill and order of different shops": """
        SELECT b.bill_no FROM bills b JOIN orders o ON o.id = b.order_id
        WHERE b.shop_id <> o.shop_id""",
    "bill paid more than its total": """
        SELECT b.bill_no FROM bills b JOIN payment_allocations a ON a.bill_id = b.id
        GROUP BY b.id HAVING sum(a.amount) > b.total""",
    "payment used more than its amount": """
        SELECT p.id FROM payments p JOIN payment_allocations a ON a.payment_id = p.id
        GROUP BY p.id HAVING sum(a.amount) > p.amount""",
    "voided payment still pays a bill": """
        SELECT p.id FROM payments p JOIN payment_allocations a ON a.payment_id = p.id
        WHERE p.voided_at IS NOT NULL""",
    "money of one shop on the bill of another": """
        SELECT p.id FROM payments p JOIN payment_allocations a ON a.payment_id = p.id
        JOIN bills b ON b.id = a.bill_id WHERE b.shop_id <> p.shop_id""",
    "unused money although a bill is unpaid": """
        SELECT u.username FROM users u
        WHERE (SELECT coalesce(sum(total), 0) FROM bills WHERE shop_id = u.id)
            > (SELECT coalesce(sum(a.amount), 0) FROM payment_allocations a
               JOIN bills b ON b.id = a.bill_id WHERE b.shop_id = u.id)
        AND (SELECT coalesce(sum(amount), 0) FROM payments
             WHERE shop_id = u.id AND voided_at IS NULL)
            > (SELECT coalesce(sum(a.amount), 0) FROM payment_allocations a
               JOIN payments p ON p.id = a.payment_id WHERE p.shop_id = u.id)""",
}

BALANCES = """
    SELECT u.username,
        (SELECT coalesce(sum(total), 0) FROM bills WHERE shop_id = u.id)
        - (SELECT coalesce(sum(amount), 0) FROM payments
           WHERE shop_id = u.id AND voided_at IS NULL)
    FROM users u WHERE u.role = 'shop'"""


def check_books(admin: Api) -> dict[str, Decimal]:
    """Fail when anything does not add up. Returns the debt of every shop."""
    with engine.connect() as connection:
        problems = {
            what: found
            for what, query in WRONG.items()
            if (found := connection.execute(text(query)).scalars().all())
        }
        balances = {name: debt for name, debt in connection.execute(text(BALANCES))}
    assert not problems, problems

    # What people see on the screen must be the same numbers.
    shown = admin("GET", "/shops", params={"limit": 100})["items"]
    assert {shop["username"]: Decimal(shop["balance"]) for shop in shown} == balances
    owed = [debt for debt in balances.values() if debt > 0]
    summary = admin("GET", "/admin/summary")
    assert Decimal(summary["total_debt"]) == sum(owed)
    assert summary["shops_owing"] == len(owed)
    return balances
