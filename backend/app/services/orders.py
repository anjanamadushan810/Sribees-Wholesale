import uuid
from dataclasses import dataclass
from datetime import UTC, datetime
from decimal import Decimal
from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Bill, Order, OrderItem, Product, User
from app.services import online
from app.services.billing import add_payment, apply_credit, bill_due, lock_shop
from app.services.stock import change_stock

MAX_TOTAL = Decimal("9999999999.99")


class OrderProblem(Exception):
    """The request cannot be done. `code` and `details` go to the app."""

    def __init__(self, code: str, /, **details: Any) -> None:
        super().__init__(code)
        self.code = code
        self.details = details


@dataclass
class CartLine:
    product_id: uuid.UUID
    qty: int
    shop_price: Decimal


@dataclass
class DeliveredLine:
    item_id: uuid.UUID
    qty: int
    return_rest_to_stock: bool


def lock_products(db: Session, product_ids: set[uuid.UUID]) -> dict[uuid.UUID, Product]:
    """Lock in id order, so two orders for the same goods cannot block each other forever."""
    rows = db.scalars(
        select(Product)
        .where(Product.id.in_(product_ids))
        .order_by(Product.id)
        .with_for_update()
        .execution_options(populate_existing=True)
    )
    return {product.id: product for product in rows}


def lock_pending_order(db: Session, order: Order) -> None:
    lock_shop(db, order.shop_id)
    db.refresh(order, with_for_update=True)
    if order.status != "pending":
        raise OrderProblem("order_closed", status=order.status)


def place_order(
    db: Session, shop: User, lines: list[CartLine], note: str, client_request_id: uuid.UUID
) -> Order:
    lock_shop(db, shop.id)
    existing = db.scalar(
        select(Order).where(Order.shop_id == shop.id, Order.client_request_id == client_request_id)
    )
    if existing:
        return existing

    products = lock_products(db, {line.product_id for line in lines})
    problems: list[dict[str, Any]] = []
    for line in lines:
        product = products.get(line.product_id)
        problem: dict[str, Any] | None = None
        if product is None or not product.is_active:
            problem = {"reason": "unavailable"}
        elif line.qty > product.stock_qty:
            problem = {"reason": "not_enough_stock", "stock_qty": product.stock_qty}
        elif line.shop_price != product.shop_price:
            problem = {"reason": "price_changed", "shop_price": f"{product.shop_price:.2f}"}
        if problem:
            problems.append({"product_id": str(line.product_id), **problem})
    if problems:
        raise OrderProblem("cart_problems", items=problems)
    if sum(line.shop_price * line.qty for line in lines) > MAX_TOTAL:
        raise OrderProblem("order_too_large")

    order_id = uuid.uuid4()
    take_online(db, order_id, lines, products)
    order = Order(id=order_id, shop_id=shop.id, note=note, client_request_id=client_request_id)
    db.add(order)
    db.flush()
    for line in lines:
        product = products[line.product_id]
        change_stock(db, product, -line.qty, "order", shop.id, order.id)
        db.add(
            OrderItem(
                order_id=order.id,
                product_id=product.id,
                name=product.name,
                size_text=product.size_text,
                unit_price=product.shop_price,
                mrp=product.mrp,
                qty_ordered=line.qty,
            )
        )
    db.flush()
    return order


def take_online(
    db: Session, order_id: uuid.UUID, lines: list[CartLine], products: dict[uuid.UUID, Product]
) -> None:
    """Take the goods that belong to Sribees Online. It may have less than our copy says."""
    keys = {products[line.product_id].online_key: line for line in lines}
    keys.pop(None, None)
    if not keys:
        return
    try:
        online.take(order_id, [online.line_for(key, line.qty) for key, line in keys.items()])
        online.confirm(db, order_id)
    except online.OnlineShort as short:
        raise OrderProblem(
            "cart_problems",
            items=[
                {
                    "product_id": str(keys[key].product_id),
                    "reason": "not_enough_stock" if left else "unavailable",
                    **({"stock_qty": left} if left else {}),
                }
                for key, left in short.stock.items()
            ],
        ) from short
    except online.OnlineProblem as problem:
        online.give_up(order_id)
        online.logger.error("Order %s refused: %s", order_id, problem)
        raise OrderProblem("online_unavailable") from problem


def cancel_order(db: Session, order: Order, admin: User) -> None:
    lock_pending_order(db, order)
    products = lock_products(db, {item.product_id for item in order.items})
    for item in order.items:
        change_stock(db, products[item.product_id], item.qty_ordered, "cancel", admin.id, order.id)
    online.give_back(db, order.id)
    order.status = "cancelled"
    order.cancelled_at = datetime.now(UTC)


def deliver_order(
    db: Session, order: Order, admin: User, lines: list[DeliveredLine], received: Decimal | None
) -> Bill:
    """Mark as delivered, create the bill and record the money taken, all together.

    `received` is the money taken at the door; None means the whole bill was paid.
    """
    lock_pending_order(db, order)
    delivered = {line.item_id: line for line in lines}
    if len(delivered) != len(lines) or delivered.keys() != {item.id for item in order.items}:
        raise OrderProblem("items_do_not_match")
    if any(delivered[item.id].qty > item.qty_ordered for item in order.items):
        raise OrderProblem("more_than_ordered")
    if not any(line.qty for line in lines):
        raise OrderProblem("nothing_delivered")

    products = lock_products(db, {item.product_id for item in order.items})
    total = Decimal(0)
    back: dict[str, int] = {}
    for item in order.items:
        line = delivered[item.id]
        item.qty_delivered = line.qty
        total += item.unit_price * line.qty
        if line.return_rest_to_stock:
            rest = item.qty_ordered - line.qty
            product = products[item.product_id]
            change_stock(db, product, rest, "short_return", admin.id, order.id)
            if rest and product.online_key:
                back[product.online_key] = rest
    if back:
        online.give_back(db, order.id, back)
    now = datetime.now(UTC)
    order.status = "delivered"
    order.delivered_at = now

    bill = Bill(shop_id=order.shop_id, order_id=order.id, kind="order", total=total, issued_at=now)
    db.add(bill)
    db.flush()
    apply_credit(db, order.shop_id)
    amount = bill_due(db, bill) if received is None else received
    if amount > 0:
        # An order is delivered once, so its id also identifies this payment.
        add_payment(
            db,
            shop_id=order.shop_id,
            amount=amount,
            admin=admin,
            client_request_id=order.id,
            paid_at=now,
            bill=bill,
        )
    return bill
