import uuid
from datetime import UTC, datetime, timedelta

from fastapi import APIRouter
from pydantic import AwareDatetime, BaseModel

from app.api.deps import CurrentAdmin, Db
from app.api.errors import api_error, not_found
from app.api.schemas import Money, OptionalText, PaymentOut, RequiredText
from app.api.shops import get_shop
from app.models import Payment
from app.services.billing import add_payment, find_payment, lock_shop, void_payment

router = APIRouter(tags=["payments"])


class PaymentIn(BaseModel):
    client_request_id: uuid.UUID
    amount: Money
    paid_at: AwareDatetime | None = None
    note: OptionalText = ""


class VoidIn(BaseModel):
    reason: RequiredText


def check_paid_at(paid_at: datetime | None) -> None:
    # Phone clocks can be a little ahead.
    if paid_at and paid_at > datetime.now(UTC) + timedelta(minutes=5):
        raise api_error(422, "date_in_future")


@router.post("/shops/{shop_id}/payments", status_code=201)
def receive_payment(shop_id: uuid.UUID, body: PaymentIn, admin: CurrentAdmin, db: Db) -> PaymentOut:
    """Money for the whole account. It pays the oldest bills first."""
    check_paid_at(body.paid_at)
    get_shop(db, shop_id)
    lock_shop(db, shop_id)
    payment = find_payment(db, shop_id, body.client_request_id)
    if payment is None:
        payment = add_payment(
            db,
            shop_id=shop_id,
            amount=body.amount,
            admin=admin,
            client_request_id=body.client_request_id,
            paid_at=body.paid_at,
            note=body.note,
        )
        db.commit()
    return PaymentOut.model_validate(payment)


@router.post("/payments/{payment_id}/void")
def void(payment_id: uuid.UUID, body: VoidIn, _: CurrentAdmin, db: Db) -> PaymentOut:
    payment = db.get(Payment, payment_id)
    if payment is None:
        raise not_found()
    lock_shop(db, payment.shop_id)
    db.refresh(payment)
    if payment.voided_at:
        raise api_error(409, "already_voided")
    void_payment(db, payment, body.reason)
    db.commit()
    return PaymentOut.model_validate(payment)
