import uuid
from decimal import Decimal

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy import delete, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import Db, Limit, Offset, current_admin
from app.api.errors import api_error, not_found
from app.api.schemas import Money, OptionalText, Page, Password, RequiredText, ShopOut, Text
from app.models import Bill, LoginSession, User
from app.services.accounts import normalize_username, set_password
from app.services.billing import shop_balance, shop_balance_sql

router = APIRouter(prefix="/shops", tags=["shops"], dependencies=[Depends(current_admin)])


class ShopIn(BaseModel):
    username: Text
    password: Password
    shop_name: RequiredText
    owner_name: OptionalText = ""
    phone: OptionalText = ""
    address: OptionalText = ""
    # Debt from before the app was used.
    opening_balance: Money | None = None


class ShopPatch(BaseModel):
    shop_name: RequiredText | None = None
    owner_name: OptionalText | None = None
    phone: OptionalText | None = None
    address: OptionalText | None = None
    is_active: bool | None = None


class ResetPasswordIn(BaseModel):
    password: Password


def get_shop(db: Session, shop_id: uuid.UUID) -> User:
    shop = db.get(User, shop_id)
    if shop is None or shop.role != "shop":
        raise not_found()
    return shop


def build_shop(shop: User, balance: Decimal) -> ShopOut:
    fields = {name: getattr(shop, name) for name in ShopOut.model_fields if name != "balance"}
    return ShopOut(**fields, balance=balance)


def shop_out(db: Session, shop: User) -> ShopOut:
    return build_shop(shop, shop_balance(db, shop.id))


@router.get("")
def list_shops(db: Db, search: Text = "", limit: Limit = 50, offset: Offset = 0) -> Page[ShopOut]:
    """The shops that owe the most come first."""
    shops = select(User, shop_balance_sql.label("balance")).where(User.role == "shop")
    for word in search.split():
        shops = shops.where(
            or_(
                User.shop_name.icontains(word, autoescape=True),
                User.owner_name.icontains(word, autoescape=True),
                User.username.icontains(word, autoescape=True),
                User.phone.icontains(word, autoescape=True),
            )
        )
    total = db.scalar(select(func.count()).select_from(shops.with_only_columns(User.id).subquery()))
    rows = db.execute(
        shops.order_by(shop_balance_sql.desc(), User.shop_name, User.id).limit(limit).offset(offset)
    )
    return Page(items=[build_shop(shop, balance) for shop, balance in rows], total=total)


@router.post("", status_code=201)
def create_shop(body: ShopIn, db: Db) -> ShopOut:
    try:
        username = normalize_username(body.username)
    except ValueError as error:
        raise api_error(422, "bad_username") from error
    shop = User(
        role="shop",
        username=username,
        **body.model_dump(exclude={"username", "password", "opening_balance"}),
    )
    try:
        set_password(db, shop, body.password)
    except ValueError as error:
        raise api_error(422, "bad_password") from error
    db.add(shop)
    try:
        db.flush()
    except IntegrityError as error:
        raise api_error(409, "username_taken") from error
    if body.opening_balance:
        db.add(Bill(shop_id=shop.id, kind="opening", total=body.opening_balance))
    db.commit()
    return shop_out(db, shop)


@router.get("/{shop_id}")
def read_shop(shop_id: uuid.UUID, db: Db) -> ShopOut:
    return shop_out(db, get_shop(db, shop_id))


@router.patch("/{shop_id}")
def update_shop(shop_id: uuid.UUID, body: ShopPatch, db: Db) -> ShopOut:
    shop = get_shop(db, shop_id)
    for field, value in body.model_dump(exclude_none=True).items():
        setattr(shop, field, value)
    if not shop.is_active:
        db.execute(delete(LoginSession).where(LoginSession.user_id == shop.id))
    db.commit()
    return shop_out(db, shop)


@router.post("/{shop_id}/reset-password", status_code=204)
def reset_password(shop_id: uuid.UUID, body: ResetPasswordIn, db: Db) -> None:
    try:
        set_password(db, get_shop(db, shop_id), body.password)
    except ValueError as error:
        raise api_error(422, "bad_password") from error
    db.commit()
