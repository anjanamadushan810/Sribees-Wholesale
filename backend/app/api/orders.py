import uuid
from decimal import Decimal
from typing import Annotated, Literal

from fastapi import APIRouter, BackgroundTasks, HTTPException
from pydantic import BaseModel, Field, model_validator
from sqlalchemy import func, select
from sqlalchemy.orm import Session, joinedload, selectinload

from app.api.deps import CurrentAdmin, CurrentShop, CurrentUser, Db, Limit, Offset
from app.api.errors import api_error, not_found
from app.api.schemas import Money, OptionalText, OrderOut, Page
from app.models import Order, User
from app.services import online
from app.services.orders import (
    CartLine,
    DeliveredLine,
    OrderProblem,
    cancel_order,
    deliver_order,
    place_order,
)

router = APIRouter(prefix="/orders", tags=["orders"])


class CartLineIn(BaseModel):
    product_id: uuid.UUID
    qty: Annotated[int, Field(ge=1, le=1_000_000)]
    # What the shop saw on the screen. A different current price refuses the order.
    shop_price: Money


class OrderIn(BaseModel):
    client_request_id: uuid.UUID
    note: OptionalText = ""
    items: Annotated[list[CartLineIn], Field(min_length=1, max_length=300)]

    @model_validator(mode="after")
    def each_product_once(self) -> "OrderIn":
        if len({item.product_id for item in self.items}) != len(self.items):
            raise ValueError("each product may appear only once")
        return self


class DeliveredItemIn(BaseModel):
    item_id: uuid.UUID
    qty: Annotated[int, Field(ge=0, le=1_000_000)]
    return_rest_to_stock: bool = False


class DeliverIn(BaseModel):
    items: list[DeliveredItemIn]
    payment: Literal["full", "partial", "none"]
    amount: Money | None = None

    @model_validator(mode="after")
    def amount_only_for_partial(self) -> "DeliverIn":
        if (self.payment == "partial") != (self.amount is not None):
            raise ValueError("amount is needed for a partial payment, and only then")
        return self


def get_order(db: Session, order_id: uuid.UUID, user: User) -> Order:
    order = db.get(Order, order_id)
    if order is None or (user.role != "admin" and order.shop_id != user.id):
        raise not_found()
    return order


def refused(problem: OrderProblem) -> HTTPException:
    return api_error(409, problem.code, **problem.details)


@router.post("", status_code=201)
def create_order(body: OrderIn, shop: CurrentShop, db: Db) -> OrderOut:
    lines = [CartLine(item.product_id, item.qty, item.shop_price) for item in body.items]
    try:
        order = place_order(db, shop, lines, body.note, body.client_request_id)
    except OrderProblem as problem:
        raise refused(problem) from problem
    db.commit()
    return OrderOut.model_validate(order)


@router.get("")
def list_orders(
    user: CurrentUser,
    db: Db,
    status: Literal["pending", "delivered", "cancelled"] | None = None,
    shop_id: uuid.UUID | None = None,
    limit: Limit = 50,
    offset: Offset = 0,
) -> Page[OrderOut]:
    orders = select(Order)
    if user.role != "admin":
        orders = orders.where(Order.shop_id == user.id)
    elif shop_id:
        orders = orders.where(Order.shop_id == shop_id)
    if status:
        orders = orders.where(Order.status == status)
    total = db.scalar(select(func.count()).select_from(orders.subquery()))
    rows = db.scalars(
        orders.options(joinedload(Order.shop), joinedload(Order.bill), selectinload(Order.items))
        .order_by(Order.order_no.desc())
        .limit(limit)
        .offset(offset)
    )
    return Page(items=[OrderOut.model_validate(row) for row in rows], total=total)


@router.get("/{order_id}")
def read_order(order_id: uuid.UUID, user: CurrentUser, db: Db) -> OrderOut:
    return OrderOut.model_validate(get_order(db, order_id, user))


@router.post("/{order_id}/cancel")
def cancel(
    order_id: uuid.UUID, admin: CurrentAdmin, db: Db, afterwards: BackgroundTasks
) -> OrderOut:
    order = get_order(db, order_id, admin)
    try:
        cancel_order(db, order, admin)
    except OrderProblem as problem:
        raise refused(problem) from problem
    db.commit()
    if online.enabled():
        afterwards.add_task(online.send_returns)
    return OrderOut.model_validate(order)


@router.post("/{order_id}/deliver")
def deliver(
    order_id: uuid.UUID,
    body: DeliverIn,
    admin: CurrentAdmin,
    db: Db,
    afterwards: BackgroundTasks,
) -> OrderOut:
    order = get_order(db, order_id, admin)
    lines = [
        DeliveredLine(item.item_id, item.qty, item.return_rest_to_stock) for item in body.items
    ]
    received = None if body.payment == "full" else (body.amount or Decimal(0))
    try:
        deliver_order(db, order, admin, lines, received)
    except OrderProblem as problem:
        raise refused(problem) from problem
    db.commit()
    if online.enabled():
        afterwards.add_task(online.send_returns)
    return OrderOut.model_validate(order)
