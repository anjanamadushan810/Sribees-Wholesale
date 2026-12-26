import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any

from sqlalchemy import (
    BigInteger,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Numeric,
    Text,
    UniqueConstraint,
    func,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


class Base(DeclarativeBase):
    type_annotation_map = {
        str: Text,
        datetime: DateTime(timezone=True),
        Decimal: Numeric(12, 2),
    }

    id: Mapped[uuid.UUID] = mapped_column(
        primary_key=True, default=uuid.uuid4, server_default=text("gen_random_uuid()")
    )
    created_at: Mapped[datetime] = mapped_column(server_default=func.now())


class User(Base):
    __tablename__ = "users"
    __table_args__ = (
        CheckConstraint("username = lower(username)"),
        CheckConstraint("role IN ('admin', 'shop')"),
    )

    username: Mapped[str] = mapped_column(unique=True)
    password_hash: Mapped[str]
    role: Mapped[str]
    shop_name: Mapped[str] = mapped_column(server_default="")
    owner_name: Mapped[str] = mapped_column(server_default="")
    phone: Mapped[str] = mapped_column(server_default="")
    address: Mapped[str] = mapped_column(server_default="")
    is_active: Mapped[bool] = mapped_column(default=True, server_default=text("true"))


class LoginSession(Base):
    __tablename__ = "sessions"

    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id"), index=True)
    token_hash: Mapped[str] = mapped_column(unique=True)
    expires_at: Mapped[datetime]
    last_used_at: Mapped[datetime] = mapped_column(server_default=func.now())

    user: Mapped[User] = relationship()


class DeviceToken(Base):
    __tablename__ = "device_tokens"

    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id"), index=True)
    token: Mapped[str] = mapped_column(unique=True)
    updated_at: Mapped[datetime] = mapped_column(server_default=func.now())


class Product(Base):
    __tablename__ = "products"
    __table_args__ = (
        CheckConstraint("size_value > 0"),
        CheckConstraint("size_unit IN ('g', 'kg', 'ml', 'l')"),
        CheckConstraint("(size_value IS NULL) = (size_unit IS NULL)"),
        CheckConstraint("shop_price > 0"),
        CheckConstraint("mrp > 0"),
        CheckConstraint("stock_qty >= 0"),
    )

    name: Mapped[str]
    size_value: Mapped[Decimal | None]
    size_unit: Mapped[str | None]
    photo_path: Mapped[str | None]
    shop_price: Mapped[Decimal]
    mrp: Mapped[Decimal]
    stock_qty: Mapped[int] = mapped_column(default=0, server_default=text("0"))
    is_active: Mapped[bool] = mapped_column(default=True, server_default=text("true"))
    client_request_id: Mapped[uuid.UUID | None] = mapped_column(unique=True)
    # Set for goods of Sribees Online: "<product id>:<variant id or nothing>".
    online_key: Mapped[str | None] = mapped_column(unique=True)
    online_photo_url: Mapped[str | None]

    @property
    def is_online(self) -> bool:
        return self.online_key is not None

    @property
    def size_text(self) -> str:
        """For example "500 g" or "1.5 l"; empty when the name says it all."""
        if self.size_value is None:
            return ""
        return f"{self.size_value.normalize():f} {self.size_unit}"

    @property
    def photo_url(self) -> str | None:
        return f"/media/{self.photo_path}" if self.photo_path else None


class Order(Base):
    __tablename__ = "orders"
    __table_args__ = (
        CheckConstraint("status IN ('pending', 'delivered', 'cancelled')"),
        UniqueConstraint("shop_id", "client_request_id"),
    )

    order_no: Mapped[int] = mapped_column(
        BigInteger, unique=True, server_default=text("nextval('order_no_seq')")
    )
    shop_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id"), index=True)
    status: Mapped[str] = mapped_column(default="pending", server_default="pending", index=True)
    note: Mapped[str] = mapped_column(default="", server_default="")
    client_request_id: Mapped[uuid.UUID]
    delivered_at: Mapped[datetime | None]
    cancelled_at: Mapped[datetime | None]

    shop: Mapped[User] = relationship()
    items: Mapped[list["OrderItem"]] = relationship(order_by="OrderItem.name")
    bill: Mapped["Bill | None"] = relationship(back_populates="order")

    @property
    def shop_name(self) -> str:
        return self.shop.shop_name

    @property
    def total(self) -> Decimal:
        """What was delivered; before that, what was ordered."""
        total = Decimal(0)
        for item in self.items:
            qty = item.qty_ordered if item.qty_delivered is None else item.qty_delivered
            total += item.unit_price * qty
        return total


class OrderItem(Base):
    """The name, size and prices are copies, so later product edits do not change old bills."""

    __tablename__ = "order_items"
    __table_args__ = (
        CheckConstraint("qty_ordered > 0"),
        CheckConstraint("qty_delivered BETWEEN 0 AND qty_ordered"),
        UniqueConstraint("order_id", "product_id"),
    )

    order_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("orders.id"))
    product_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("products.id"), index=True)
    name: Mapped[str]
    size_text: Mapped[str]
    unit_price: Mapped[Decimal]
    mrp: Mapped[Decimal]
    qty_ordered: Mapped[int]
    qty_delivered: Mapped[int | None]


class StockMovement(Base):
    __tablename__ = "stock_movements"
    __table_args__ = (
        CheckConstraint("change <> 0"),
        CheckConstraint(
            "reason IN ('initial', 'adjust', 'order', 'cancel', 'short_return', 'online')"
        ),
        CheckConstraint("(reason = 'online') = (user_id IS NULL)"),
        UniqueConstraint("product_id", "client_request_id"),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("products.id"), index=True)
    change: Mapped[int]
    reason: Mapped[str]
    order_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("orders.id"))
    # Empty when the sync with Sribees Online changed it.
    user_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    # Only for changes typed by the admin; an order has its own id.
    client_request_id: Mapped[uuid.UUID | None]


class OnlineHold(Base):
    """The goods an order took from Sribees Online; it has the order's id."""

    __tablename__ = "online_holds"
    __table_args__ = (CheckConstraint("status IN ('taking', 'taken', 'returning', 'returned')"),)

    status: Mapped[str] = mapped_column(index=True)
    give_back: Mapped[list[dict[str, Any]] | None] = mapped_column(JSONB(none_as_null=True))


class Bill(Base):
    __tablename__ = "bills"
    __table_args__ = (
        CheckConstraint("total > 0"),
        CheckConstraint("(kind = 'order') = (order_id IS NOT NULL)"),
        CheckConstraint("kind IN ('order', 'opening')"),
    )

    bill_no: Mapped[int] = mapped_column(
        BigInteger, unique=True, server_default=text("nextval('bill_no_seq')")
    )
    shop_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id"), index=True)
    order_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("orders.id"), unique=True)
    kind: Mapped[str]
    total: Mapped[Decimal]
    issued_at: Mapped[datetime] = mapped_column(server_default=func.now())

    shop: Mapped[User] = relationship()
    order: Mapped[Order | None] = relationship(back_populates="bill")


class Payment(Base):
    __tablename__ = "payments"
    __table_args__ = (
        CheckConstraint("amount > 0"),
        CheckConstraint("kind IN ('account', 'bill')"),
        UniqueConstraint("shop_id", "client_request_id"),
    )

    shop_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id"), index=True)
    amount: Mapped[Decimal]
    kind: Mapped[str]
    note: Mapped[str] = mapped_column(default="", server_default="")
    paid_at: Mapped[datetime]
    created_by: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id"))
    client_request_id: Mapped[uuid.UUID]
    voided_at: Mapped[datetime | None]
    void_reason: Mapped[str | None]


class PaymentAllocation(Base):
    """How much of a payment went to which bill."""

    __tablename__ = "payment_allocations"
    __table_args__ = (
        CheckConstraint("amount > 0"),
        UniqueConstraint("payment_id", "bill_id"),
    )

    payment_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("payments.id"))
    bill_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("bills.id"), index=True)
    amount: Mapped[Decimal]
