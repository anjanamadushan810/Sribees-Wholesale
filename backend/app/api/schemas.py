import uuid
from datetime import datetime
from decimal import Decimal
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, StringConstraints

Money = Annotated[Decimal, Field(gt=0, max_digits=12, decimal_places=2)]
RequiredText = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)
]
OptionalText = Annotated[str, StringConstraints(strip_whitespace=True, max_length=500)]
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
    size_value: Decimal
    size_unit: str
    size_text: str
    photo_url: str | None
    shop_price: Decimal
    mrp: Decimal
    stock_qty: int
    is_active: bool


class ShopOut(UserOut):
    phone: str
    address: str
    is_active: bool
    created_at: datetime
