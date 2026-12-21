"""All rules about bills, payments and debt.

A shop's balance is its bills minus its payments that were not voided. It is
always calculated, never stored. Allocations say which payment paid which bill.
A shop never has both an unpaid bill and money left over: leftover money goes to
the oldest unpaid bill right away. Every function that writes needs the shop
locked first with `lock_shop`.
"""

import uuid
from datetime import UTC, datetime
from decimal import Decimal

from sqlalchemy import ColumnElement, delete, func, select
from sqlalchemy.orm import Session

from app.models import Bill, Payment, PaymentAllocation, User

ZERO = Decimal(0)

bill_paid: ColumnElement[Decimal] = (
    select(func.coalesce(func.sum(PaymentAllocation.amount), 0))
    .where(PaymentAllocation.bill_id == Bill.id)
    .correlate(Bill)
    .scalar_subquery()
)
bill_remaining: ColumnElement[Decimal] = Bill.total - bill_paid

_payment_used = (
    select(func.coalesce(func.sum(PaymentAllocation.amount), 0))
    .where(PaymentAllocation.payment_id == Payment.id)
    .correlate(Payment)
    .scalar_subquery()
)
_payment_left = Payment.amount - _payment_used

_billed = (
    select(func.coalesce(func.sum(Bill.total), 0))
    .where(Bill.shop_id == User.id)
    .correlate(User)
    .scalar_subquery()
)
_received = (
    select(func.coalesce(func.sum(Payment.amount), 0))
    .where(Payment.shop_id == User.id, Payment.voided_at.is_(None))
    .correlate(User)
    .scalar_subquery()
)
shop_balance_sql: ColumnElement[Decimal] = _billed - _received


def lock_shop(db: Session, shop_id: uuid.UUID) -> None:
    db.execute(select(User.id).where(User.id == shop_id).with_for_update(key_share=True))


def shop_balance(db: Session, shop_id: uuid.UUID) -> Decimal:
    """What the shop owes. Negative when it has paid in advance."""
    return db.scalar(select(shop_balance_sql).where(User.id == shop_id)) or ZERO


def bill_due(db: Session, bill: Bill) -> Decimal:
    return db.scalar(select(bill_remaining).where(Bill.id == bill.id)) or ZERO


def _allocate(db: Session, payment_id: uuid.UUID, bill_id: uuid.UUID, amount: Decimal) -> None:
    allocation = db.scalar(
        select(PaymentAllocation).where(
            PaymentAllocation.payment_id == payment_id, PaymentAllocation.bill_id == bill_id
        )
    )
    if allocation:
        allocation.amount += amount
    else:
        db.add(PaymentAllocation(payment_id=payment_id, bill_id=bill_id, amount=amount))
    db.flush()


def apply_credit(db: Session, shop_id: uuid.UUID) -> None:
    """Put money that is not on a bill yet onto the oldest unpaid bills."""
    payments = db.execute(
        select(Payment.id, _payment_left)
        .where(Payment.shop_id == shop_id, Payment.voided_at.is_(None), _payment_left > 0)
        .order_by(Payment.paid_at, Payment.created_at)
    ).all()
    if not payments:
        return
    unpaid = db.execute(
        select(Bill.id, bill_remaining)
        .where(Bill.shop_id == shop_id, bill_remaining > 0)
        .order_by(Bill.issued_at, Bill.bill_no)
    )
    bills = [(bill_id, due) for bill_id, due in unpaid]
    for payment_id, money in payments:
        while money > 0 and bills:
            bill_id, due = bills.pop(0)
            amount = min(money, due)
            _allocate(db, payment_id, bill_id, amount)
            money -= amount
            if amount < due:
                bills.insert(0, (bill_id, due - amount))


def find_payment(db: Session, shop_id: uuid.UUID, client_request_id: uuid.UUID) -> Payment | None:
    return db.scalar(
        select(Payment).where(
            Payment.shop_id == shop_id, Payment.client_request_id == client_request_id
        )
    )


def add_payment(
    db: Session,
    *,
    shop_id: uuid.UUID,
    amount: Decimal,
    admin: User,
    client_request_id: uuid.UUID,
    paid_at: datetime | None = None,
    note: str = "",
    bill: Bill | None = None,
) -> Payment:
    """Record money received. It goes to `bill` first, then to the oldest unpaid bills."""
    payment = Payment(
        shop_id=shop_id,
        amount=amount,
        kind="bill" if bill else "account",
        note=note,
        paid_at=paid_at or datetime.now(UTC),
        created_by=admin.id,
        client_request_id=client_request_id,
    )
    db.add(payment)
    db.flush()
    if bill:
        to_bill = min(amount, bill_due(db, bill))
        if to_bill > 0:
            _allocate(db, payment.id, bill.id, to_bill)
    apply_credit(db, shop_id)
    return payment


def void_payment(db: Session, payment: Payment, reason: str) -> None:
    """Cancel a payment entered by mistake. It stays in the history."""
    payment.voided_at = datetime.now(UTC)
    payment.void_reason = reason
    db.execute(delete(PaymentAllocation).where(PaymentAllocation.payment_id == payment.id))
    db.flush()
    apply_credit(db, payment.shop_id)
