"""Small parts on their own: no requests and no stored data."""

from decimal import Decimal
from io import BytesIO

import pytest
from PIL import Image
from pydantic import BaseModel, ValidationError

from app.api.schemas import Money, MoneyOut
from app.core import security
from app.models import Order, OrderItem, Product
from app.services import login_limit, photos
from app.services.accounts import normalize_username


class Price(BaseModel):
    amount: Money


class Shown(BaseModel):
    amount: MoneyOut


@pytest.mark.parametrize("good", ["0.01", "1", "1250.5", "9999999999.99"])
def test_money_is_accepted_exactly(good: str) -> None:
    assert Price(amount=good).amount == Decimal(good)


@pytest.mark.parametrize(
    "bad", ["0", "-1", "0.001", "10.555", "10000000000", "NaN", "Infinity", "abc", ""]
)
def test_money_that_is_not_an_amount_is_refused(bad: str) -> None:
    with pytest.raises(ValidationError):
        Price(amount=bad)


def test_money_is_sent_as_text_with_two_decimals() -> None:
    assert Shown(amount=Decimal("7")).model_dump_json() == '{"amount":"7.00"}'
    assert Shown(amount=Decimal("-0.05")).model_dump_json() == '{"amount":"-0.05"}'
    # 0.1 + 0.2 is 0.30000000000000004 when a computer uses floating point.
    assert Shown(amount=Decimal("0.1") + Decimal("0.2")).amount == Decimal("0.3")


def test_order_total_uses_delivered_amounts_when_there_are_any() -> None:
    order = Order(
        items=[
            OrderItem(unit_price=Decimal("10.10"), qty_ordered=3, qty_delivered=None),
            OrderItem(unit_price=Decimal("0.35"), qty_ordered=7, qty_delivered=None),
        ]
    )
    assert order.total == Decimal("32.75")
    order.items[0].qty_delivered = 0
    order.items[1].qty_delivered = 5
    assert order.total == Decimal("1.75")


@pytest.mark.parametrize(
    ("value", "unit", "shown"),
    [("500.00", "g", "500 g"), ("1.50", "l", "1.5 l"), ("1000", "ml", "1000 ml")],
)
def test_size_text(value: str, unit: str, shown: str) -> None:
    assert Product(size_value=Decimal(value), size_unit=unit).size_text == shown


def test_usernames() -> None:
    assert normalize_username("  Nimal.1 ") == "nimal.1"
    for bad in ("ab", "a" * 31, "ni mal", "නිමල්", "a/b/c", ""):
        with pytest.raises(ValueError, match="username"):
            normalize_username(bad)


def test_passwords_and_tokens_are_never_stored_readable() -> None:
    stored = security.hash_password("secret-1")
    assert "secret-1" not in stored
    assert security.verify_password("secret-1", stored)
    assert not security.verify_password("secret-2", stored)
    assert not security.verify_password("secret-1", None)
    assert not security.verify_password("secret-1", "not a hash")
    assert security.new_token() != security.new_token()


def test_login_block_ends_and_is_only_for_one_caller(monkeypatch: pytest.MonkeyPatch) -> None:
    now = 1000.0
    monkeypatch.setattr(login_limit.time, "monotonic", lambda: now)
    limiter = login_limit.LoginLimiter()
    for _ in range(login_limit.MAX_FAILURES):
        assert not limiter.is_blocked("phone", "nimal")
        limiter.record_failure("phone", "nimal")

    assert limiter.is_blocked("phone", "nimal")
    assert not limiter.is_blocked("other phone", "nimal")
    now += login_limit.WINDOW_SECONDS + 1
    assert not limiter.is_blocked("phone", "nimal")


def test_large_photo_is_shrunk_and_keeps_its_shape() -> None:
    data = BytesIO()
    Image.new("RGB", (3000, 1500), "red").save(data, "PNG")

    name = photos.save_photo(data.getvalue())

    path = photos.settings.media_root / name
    with Image.open(path) as saved:
        assert (saved.format, saved.size) == ("JPEG", (1000, 500))
    photos.delete_photo(name)
    assert not path.exists()
    photos.delete_photo(None)
