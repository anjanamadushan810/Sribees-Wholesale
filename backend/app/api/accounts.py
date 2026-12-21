import uuid

from fastapi import APIRouter
from sqlalchemy import func, literal, null, select, union_all
from sqlalchemy.orm import Session

from app.api.deps import CurrentAdmin, CurrentShop, Db, Limit, Offset
from app.api.schemas import AccountOut, EntryOut, SummaryOut
from app.api.shops import get_shop
from app.models import Bill, Order, Payment, User
from app.services.billing import shop_balance, shop_balance_sql

router = APIRouter(tags=["accounts"])


def read_account(db: Session, shop_id: uuid.UUID, limit: int, offset: int) -> AccountOut:
    entries = union_all(
        select(
            literal("bill").label("type"),
            Bill.id.label("id"),
            Bill.kind.label("kind"),
            Bill.issued_at.label("at"),
            Bill.total.label("amount"),
            Bill.bill_no.label("bill_no"),
            literal("").label("note"),
            null().label("voided_at"),
            null().label("void_reason"),
        ).where(Bill.shop_id == shop_id),
        select(
            literal("payment"),
            Payment.id,
            Payment.kind,
            Payment.paid_at,
            Payment.amount,
            null(),
            Payment.note,
            Payment.voided_at,
            Payment.void_reason,
        ).where(Payment.shop_id == shop_id),
    ).subquery()
    rows = db.execute(
        select(entries).order_by(entries.c.at.desc(), entries.c.id).limit(limit).offset(offset)
    )
    return AccountOut(
        balance=shop_balance(db, shop_id),
        items=[EntryOut.model_validate(row) for row in rows],
        total=db.scalar(select(func.count()).select_from(entries)),
    )


@router.get("/me/account")
def my_account(shop: CurrentShop, db: Db, limit: Limit = 50, offset: Offset = 0) -> AccountOut:
    return read_account(db, shop.id, limit, offset)


@router.get("/shops/{shop_id}/account")
def shop_account(
    shop_id: uuid.UUID, _: CurrentAdmin, db: Db, limit: Limit = 50, offset: Offset = 0
) -> AccountOut:
    return read_account(db, get_shop(db, shop_id).id, limit, offset)


@router.get("/admin/summary")
def summary(_: CurrentAdmin, db: Db) -> SummaryOut:
    balances = select(shop_balance_sql.label("balance")).where(User.role == "shop").subquery()
    owing = balances.c.balance > 0
    debt, shops_owing = db.execute(
        select(
            func.coalesce(func.sum(balances.c.balance).filter(owing), 0),
            func.count().filter(owing),
        ).select_from(balances)
    ).one()
    pending = db.scalar(select(func.count()).select_from(Order).where(Order.status == "pending"))
    return SummaryOut(pending_orders=pending, total_debt=debt, shops_owing=shops_owing)
