import uuid
from datetime import datetime
from decimal import Decimal
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, PlainSerializer, StringConstraints

from app.models import Bill

Money = Annotated[Decimal, Field(gt=0, max_digits=12, decimal_places=2)]
# Always text with two decimals, so no phone ever does floating-point money.
MoneyOut = Annotated[
    Decimal, PlainSerializer(lambda value: f"{value:.2f}", return_type=str, when_used="json")
]
# PostgreSQL cannot keep the invisible NUL character.
Text = Annotated[str, StringConstraints(pattern=r"^[^\x00]*$")]
RequiredText = Annotated[
    Text, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)
]
OptionalText = Annotated[Text, StringConstraints(strip_whitespace=True, max_length=500)]
Password = Annotated[str, Field(max_length=200)]


class Output(BaseModel):
    model_config = ConfigDict(from_attributes=True)


class Page[Item](BaseModel):
    items: list[Item]
    total: int


class UserOut(Output):
    id: uuid.UUID
    username: str
    role: str
    shop_name: str
    owner_name: str


class ProductOut(Output):
    id: uuid.UUID
    name: str
    size_value: Decimal | None
    size_unit: str | None
    size_text: str
    photo_url: str | None
    shop_price: MoneyOut
    mrp: MoneyOut
    stock_qty: int
    is_active: bool
    is_online: bool


class ShopOut(UserOut):
    phone: str
    address: str
    is_active: bool
    created_at: datetime
    balance: MoneyOut


class OrderItemOut(Output):
    id: uuid.UUID
    product_id: uuid.UUID
    name: str
    size_text: str
    unit_price: MoneyOut
    mrp: MoneyOut
    qty_ordered: int
    qty_delivered: int | None


class OrderBillOut(Output):
    id: uuid.UUID
    bill_no: int


class OrderOut(Output):
    id: uuid.UUID
    order_no: int
    shop_id: uuid.UUID
    shop_name: str
    status: str
    note: str
    total: MoneyOut
    created_at: datetime
    delivered_at: datetime | None
    cancelled_at: datetime | None
    bill: OrderBillOut | None
    items: list[OrderItemOut]


class BillOut(BaseModel):
    id: uuid.UUID
    bill_no: int
    kind: str
    shop_id: uuid.UUID
    shop_name: str
    order_id: uuid.UUID | None
    issued_at: datetime
    total: MoneyOut
    paid: MoneyOut
    due: MoneyOut
    status: str

    @classmethod
    def build(cls, bill: Bill, paid: Decimal) -> "BillOut":
        due = bill.total - paid
        return cls(
            id=bill.id,
            bill_no=bill.bill_no,
            kind=bill.kind,
            shop_id=bill.shop_id,
            shop_name=bill.shop.shop_name,
            order_id=bill.order_id,
            issued_at=bill.issued_at,
            total=bill.total,
            paid=paid,
            due=due,
            status="paid" if due == 0 else "partly_paid" if paid else "unpaid",
        )


class BillPaymentOut(BaseModel):
    payment_id: uuid.UUID
    paid_at: datetime
    amount: MoneyOut


class BillDetailOut(BillOut):
    items: list[OrderItemOut]
    payments: list[BillPaymentOut]


class PaymentOut(Output):
    id: uuid.UUID
    shop_id: uuid.UUID
    amount: MoneyOut
    kind: str
    note: str
    paid_at: datetime
    voided_at: datetime | None
    void_reason: str | None


class EntryOut(Output):
    """One line of a shop's account: a bill or a payment."""

    type: str
    id: uuid.UUID
    kind: str
    at: datetime
    amount: MoneyOut
    bill_no: int | None
    note: str
    voided_at: datetime | None
    void_reason: str | None


class AccountOut(BaseModel):
    balance: MoneyOut
    items: list[EntryOut]
    total: int


class SummaryOut(BaseModel):
    pending_orders: int
    total_debt: MoneyOut
    shops_owing: int
