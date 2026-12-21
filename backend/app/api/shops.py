import uuid

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy import delete, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import Db, Limit, Offset, current_admin
from app.api.errors import api_error, not_found
from app.api.schemas import OptionalText, Page, Password, RequiredText, ShopOut
from app.models import LoginSession, User
from app.services.accounts import normalize_username, set_password

router = APIRouter(prefix="/shops", tags=["shops"], dependencies=[Depends(current_admin)])


class ShopIn(BaseModel):
    username: str
    password: Password
    shop_name: RequiredText
    owner_name: OptionalText = ""
    phone: OptionalText = ""
    address: OptionalText = ""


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


@router.get("")
def list_shops(db: Db, search: str = "", limit: Limit = 50, offset: Offset = 0) -> Page[ShopOut]:
    shops = select(User).where(User.role == "shop")
    for word in search.split():
        shops = shops.where(
            or_(
                User.shop_name.icontains(word, autoescape=True),
                User.owner_name.icontains(word, autoescape=True),
                User.username.icontains(word, autoescape=True),
                User.phone.icontains(word, autoescape=True),
            )
        )
    total = db.scalar(select(func.count()).select_from(shops.subquery()))
    rows = db.scalars(shops.order_by(User.shop_name, User.id).limit(limit).offset(offset))
    return Page(items=[ShopOut.model_validate(row) for row in rows], total=total)


@router.post("", status_code=201)
def create_shop(body: ShopIn, db: Db) -> ShopOut:
    try:
        username = normalize_username(body.username)
    except ValueError as error:
        raise api_error(422, "bad_username") from error
    shop = User(role="shop", username=username, **body.model_dump(exclude={"username", "password"}))
    try:
        set_password(db, shop, body.password)
    except ValueError as error:
        raise api_error(422, "bad_password") from error
    db.add(shop)
    try:
        db.commit()
    except IntegrityError as error:
        raise api_error(409, "username_taken") from error
    return ShopOut.model_validate(shop)


@router.get("/{shop_id}")
def read_shop(shop_id: uuid.UUID, db: Db) -> ShopOut:
    return ShopOut.model_validate(get_shop(db, shop_id))


@router.patch("/{shop_id}")
def update_shop(shop_id: uuid.UUID, body: ShopPatch, db: Db) -> ShopOut:
    shop = get_shop(db, shop_id)
    for field, value in body.model_dump(exclude_none=True).items():
        setattr(shop, field, value)
    if not shop.is_active:
        db.execute(delete(LoginSession).where(LoginSession.user_id == shop.id))
    db.commit()
    return ShopOut.model_validate(shop)


@router.post("/{shop_id}/reset-password", status_code=204)
def reset_password(shop_id: uuid.UUID, body: ResetPasswordIn, db: Db) -> None:
    try:
        set_password(db, get_shop(db, shop_id), body.password)
    except ValueError as error:
        raise api_error(422, "bad_password") from error
    db.commit()
