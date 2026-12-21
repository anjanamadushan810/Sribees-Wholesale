import uuid
from typing import Literal

from fastapi import APIRouter
from pydantic import AwareDatetime, BaseModel
from sqlalchemy import func, select
from sqlalchemy.orm import Session, joinedload

from app.api.deps import CurrentAdmin, CurrentUser, Db, Limit, Offset
from app.api.errors import api_error, not_found
from app.api.payments import check_paid_at
from app.api.schemas import (
    BillDetailOut,
    BillOut,
    BillPaymentOut,
    Money,
    OptionalText,
    OrderItemOut,
    Page,
)
from app.models import Bill, Payment, PaymentAllocation, User
from app.services.billing import (
    add_payment,
    bill_due,
    bill_paid,
    bill_remaining,
    find_payment,
    lock_shop,
)

router = APIRouter(prefix="/bills", tags=["bills"])


class SettleIn(BaseModel):
    client_request_id: uuid.UUID
    # The remaining amount the admin saw. A different real amount refuses the payment.
    amount: Money
    paid_at: AwareDatetime | None = None
    note: OptionalText = ""


def get_bill(db: Session, bill_id: uuid.UUID, user: User) -> Bill:
    bill = db.get(Bill, bill_id)
    if bill is None or (user.role != "admin" and bill.shop_id != user.id):
        raise not_found()
    return bill


def bill_detail(db: Session, bill: Bill) -> BillDetailOut:
    payments = db.execute(
        select(Payment.id, Payment.paid_at, PaymentAllocation.amount)
        .join(PaymentAllocation, PaymentAllocation.payment_id == Payment.id)
        .where(PaymentAllocation.bill_id == bill.id)
        .order_by(Payment.paid_at)
    )
    items = bill.order.items if bill.order else []
    return BillDetailOut(
        **BillOut.build(bill, bill.total - bill_due(db, bill)).model_dump(),
        items=[OrderItemOut.model_validate(item) for item in items],
        payments=[
            BillPaymentOut(payment_id=payment_id, paid_at=paid_at, amount=amount)
            for payment_id, paid_at, amount in payments
        ],
    )


@router.get("")
def list_bills(
    user: CurrentUser,
    db: Db,
    status: Literal["unpaid", "paid"] | None = None,
    shop_id: uuid.UUID | None = None,
    limit: Limit = 50,
    offset: Offset = 0,
) -> Page[BillOut]:
    """`unpaid` includes partly paid bills."""
    bills = select(Bill, bill_paid)
    if user.role != "admin":
        bills = bills.where(Bill.shop_id == user.id)
    elif shop_id:
        bills = bills.where(Bill.shop_id == shop_id)
    if status:
        bills = bills.where(bill_remaining > 0 if status == "unpaid" else bill_remaining == 0)
    total = db.scalar(select(func.count()).select_from(bills.with_only_columns(Bill.id).subquery()))
    rows = db.execute(
        bills.options(joinedload(Bill.shop))
        .order_by(Bill.issued_at.desc(), Bill.bill_no.desc())
        .limit(limit)
        .offset(offset)
    )
    return Page(items=[BillOut.build(bill, paid) for bill, paid in rows], total=total)


@router.get("/{bill_id}")
def read_bill(bill_id: uuid.UUID, user: CurrentUser, db: Db) -> BillDetailOut:
    return bill_detail(db, get_bill(db, bill_id, user))


@router.post("/{bill_id}/settle")
def settle_bill(bill_id: uuid.UUID, body: SettleIn, admin: CurrentAdmin, db: Db) -> BillDetailOut:
    """Pay everything that is still owed on this one bill."""
    check_paid_at(body.paid_at)
    bill = get_bill(db, bill_id, admin)
    lock_shop(db, bill.shop_id)
    if find_payment(db, bill.shop_id, body.client_request_id) is None:
        due = bill_due(db, bill)
        if due == 0:
            raise api_error(409, "bill_already_paid")
        if due != body.amount:
            raise api_error(409, "amount_changed", due=f"{due:.2f}")
        add_payment(
            db,
            shop_id=bill.shop_id,
            amount=due,
            admin=admin,
            client_request_id=body.client_request_id,
            paid_at=body.paid_at,
            note=body.note,
            bill=bill,
        )
        db.commit()
    return bill_detail(db, bill)
