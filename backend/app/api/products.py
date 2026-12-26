import uuid
from typing import Annotated, Literal

from fastapi import APIRouter, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.api.deps import CurrentAdmin, CurrentUser, Db, Limit, Offset
from app.api.errors import api_error, not_found
from app.api.schemas import Money, Page, ProductOut, RequiredText, Text
from app.models import Product, StockMovement
from app.services.photos import MAX_BYTES, delete_photo, save_photo
from app.services.stock import change_stock

router = APIRouter(prefix="/products", tags=["products"])

MAX_QUANTITY = 1_000_000
SizeUnit = Literal["g", "kg", "ml", "l"]


class ProductIn(BaseModel):
    client_request_id: uuid.UUID
    name: RequiredText
    size_value: Money
    size_unit: SizeUnit
    shop_price: Money
    mrp: Money
    stock_qty: Annotated[int, Field(ge=0, le=MAX_QUANTITY)] = 0


class ProductPatch(BaseModel):
    name: RequiredText | None = None
    size_value: Money | None = None
    size_unit: SizeUnit | None = None
    shop_price: Money | None = None
    mrp: Money | None = None
    is_active: bool | None = None


class StockIn(BaseModel):
    client_request_id: uuid.UUID
    change: Annotated[int, Field(ge=-MAX_QUANTITY, le=MAX_QUANTITY)]


def lock_product(db: Session, product_id: uuid.UUID) -> Product:
    product = db.get(Product, product_id, with_for_update=True)
    if product is None:
        raise not_found()
    return product


def lock_own_product(db: Session, product_id: uuid.UUID) -> Product:
    """Online decides the name, photo, price and stock of its goods; the sync brings them."""
    product = lock_product(db, product_id)
    if product.is_online:
        raise api_error(409, "managed_online")
    return product


@router.get("")
def list_products(
    user: CurrentUser,
    db: Db,
    search: Text = "",
    include_inactive: bool = False,
    limit: Limit = 50,
    offset: Offset = 0,
) -> Page[ProductOut]:
    products = select(Product)
    if user.role != "admin" or not include_inactive:
        products = products.where(Product.is_active)
    if user.role != "admin":  # goods of Online are shown while there are any
        products = products.where(or_(Product.online_key.is_(None), Product.stock_qty > 0))
    for word in search.split():
        products = products.where(Product.name.icontains(word, autoescape=True))
    total = db.scalar(select(func.count()).select_from(products.subquery()))
    rows = db.scalars(products.order_by(Product.name, Product.id).limit(limit).offset(offset))
    return Page(items=[ProductOut.model_validate(row) for row in rows], total=total)


@router.post("", status_code=201)
def create_product(body: ProductIn, admin: CurrentAdmin, db: Db) -> ProductOut:
    # One new product at a time for each admin, so a repeated request finds the first one.
    db.refresh(admin, with_for_update=True)
    existing = db.scalar(select(Product).where(Product.client_request_id == body.client_request_id))
    if existing:
        return ProductOut.model_validate(existing)
    product = Product(**body.model_dump(exclude={"stock_qty"}), stock_qty=0)
    db.add(product)
    db.flush()
    change_stock(db, product, body.stock_qty, "initial", admin.id)
    db.commit()
    return ProductOut.model_validate(product)


@router.patch("/{product_id}")
def update_product(
    product_id: uuid.UUID, body: ProductPatch, _: CurrentAdmin, db: Db
) -> ProductOut:
    changes = body.model_dump(exclude_none=True)
    lock = lock_product if changes.keys() <= {"is_active"} else lock_own_product
    product = lock(db, product_id)
    for field, value in changes.items():
        setattr(product, field, value)
    db.commit()
    return ProductOut.model_validate(product)


@router.put("/{product_id}/photo")
def set_photo(product_id: uuid.UUID, file: UploadFile, _: CurrentAdmin, db: Db) -> ProductOut:
    data = file.file.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise api_error(413, "photo_too_large")
    product = lock_own_product(db, product_id)
    try:
        new_photo = save_photo(data)
    except ValueError as error:
        raise api_error(422, "bad_photo") from error
    old_photo, product.photo_path = product.photo_path, new_photo
    db.commit()
    delete_photo(old_photo)
    return ProductOut.model_validate(product)


@router.post("/{product_id}/stock")
def adjust_stock(product_id: uuid.UUID, body: StockIn, admin: CurrentAdmin, db: Db) -> ProductOut:
    """Add new goods (positive) or take away lost or damaged ones (negative)."""
    product = lock_own_product(db, product_id)
    already_done = db.scalar(
        select(StockMovement.id).where(
            StockMovement.product_id == product_id,
            StockMovement.client_request_id == body.client_request_id,
        )
    )
    if already_done:
        return ProductOut.model_validate(product)
    if product.stock_qty + body.change > MAX_QUANTITY:
        raise api_error(422, "too_much_stock")
    try:
        change_stock(
            db,
            product,
            body.change,
            "adjust",
            admin.id,
            client_request_id=body.client_request_id,
        )
    except ValueError as error:
        raise api_error(409, "not_enough_stock", stock_qty=product.stock_qty) from error
    db.commit()
    return ProductOut.model_validate(product)
