import uuid

from sqlalchemy.orm import Session

from app.models import Product, StockMovement


def change_stock(
    db: Session,
    product: Product,
    change: int,
    reason: str,
    user_id: uuid.UUID | None,
    order_id: uuid.UUID | None = None,
    client_request_id: uuid.UUID | None = None,
) -> None:
    """The only place that changes stock. The product row must be locked by the caller."""
    if change == 0:
        return
    if product.stock_qty + change < 0:
        raise ValueError("not enough stock")
    product.stock_qty += change
    db.add(
        StockMovement(
            product_id=product.id,
            change=change,
            reason=reason,
            user_id=user_id,
            order_id=order_id,
            client_request_id=client_request_id,
        )
    )
