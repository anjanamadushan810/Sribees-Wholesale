"""Goods of Sribees Online: one stock, taken and given back exactly once.

`FakeOnline` keeps the promises of the real /internal/wholesale routes, which have their
own tests in the Online backend (tests/integration/test_wholesale_internal.py).
"""

import json
import uuid
from collections.abc import Callable, Iterator
from datetime import UTC, datetime, timedelta
from io import BytesIO

import httpx
import pytest
from PIL import Image
from pydantic import SecretStr
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import OnlineHold, Order
from app.services import online
from tests.books import check_books
from tests.conftest import Api, add_product, change_stock, deliver, place

SOAP_ID, POLISH_ID, RED_ID, BLUE_ID = (str(uuid.uuid4()) for _ in range(4))
SOAP, RED, BLUE = f"{SOAP_ID}:", f"{POLISH_ID}:{RED_ID}", f"{POLISH_ID}:{BLUE_ID}"
SERVICE = "for-tests-only"


class FakeOnline:
    def __init__(self) -> None:
        self.stock = {SOAP: 10, RED: 4, BLUE: 0}
        self.price = "80.00"
        self.orders: dict[str, dict[str, int] | None] = {}
        self.down = False
        self.lose_answers = False
        self.photo_url = "https://online.test/soap-1.webp"

    def item(self, key: str, name: str, variant: str | None) -> dict:
        return {
            "product_id": key.split(":")[0],
            "variant_id": key.split(":")[1] or None,
            "name": name,
            "variant_name": variant,
            "image_url": None if variant else self.photo_url,
            "purchase_price": self.price,
            "mrp": "100.00",
            "stock": self.stock[key],
        }

    def catalog(self) -> list[dict]:
        return [
            self.item(SOAP, "Sunlight Soap 100g", None),
            self.item(RED, "Nail Polish 8ml", "Red"),
            self.item(BLUE, "Nail Polish 8ml", "Blue"),
        ]

    def answer(self, request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith(".webp"):
            assert "authorization" not in request.headers
            out = BytesIO()
            Image.new("RGB", (50, 50), "red").save(out, "WEBP")
            return httpx.Response(200, content=out.getvalue())
        assert request.headers["authorization"] == f"Bearer {SERVICE}"
        if self.down:
            raise httpx.ConnectError("down", request=request)
        if request.url.path.endswith("/catalog"):
            assert request.url.params["branch_id"] == str(settings.online_branch_id)
            return httpx.Response(200, json={"items": self.catalog()})
        body = json.loads(request.content)
        lines = body["lines"] and {
            f"{line['product_id']}:{line['variant_id'] or ''}": line["quantity"]
            for line in body["lines"]
        }
        do = self.take if request.url.path.endswith("/take") else self.put_back
        response = do(body["order_id"], lines)
        if self.lose_answers:
            raise httpx.ReadTimeout("lost", request=request)
        return response

    def take(self, order: str, lines: dict[str, int]) -> httpx.Response:
        assert order not in self.orders
        short = [key for key, qty in lines.items() if self.stock[key] < qty]
        if short:
            items = [{**online.line_for(key, 0), "stock": self.stock[key]} for key in short]
            detail = {"reason": "not_enough_stock", "items": items}
            return httpx.Response(409, json={"detail": detail})
        for key, qty in lines.items():
            self.stock[key] -= qty
        self.orders[order] = lines
        return httpx.Response(200, json={"status": "taken"})

    def put_back(self, order: str, lines: dict[str, int] | None) -> httpx.Response:
        taken = self.orders.get(order) or {}
        self.orders[order] = None  # closed: a second return finds nothing
        for key, had in taken.items():
            qty = had if lines is None else lines.get(key, 0)
            assert qty <= had
            self.stock[key] += qty
        return httpx.Response(200, json={"status": "returned"})


@pytest.fixture
def shelf(monkeypatch: pytest.MonkeyPatch) -> Iterator[FakeOnline]:
    fake = FakeOnline()

    def through_fake(make: Callable[[], httpx.Client]) -> Callable[[], httpx.Client]:
        def build() -> httpx.Client:
            with make() as real:
                return httpx.Client(
                    base_url=real.base_url,
                    headers=real.headers,
                    transport=httpx.MockTransport(fake.answer),
                )

        return build

    monkeypatch.setattr(settings, "online_api_url", "http://online.internal:8000")
    monkeypatch.setattr(settings, "online_token", SecretStr(SERVICE))
    monkeypatch.setattr(settings, "online_branch_id", uuid.uuid4())
    monkeypatch.setattr(online, "new_client", through_fake(online.new_client))
    monkeypatch.setattr(online, "new_photo_client", through_fake(online.new_photo_client))
    yield fake


def products(api: Api) -> dict[str, dict]:
    page = api("GET", "/products", params={"include_inactive": True})
    return {item["name"]: item for item in page["items"]}


def holds(db: Session) -> list[str]:
    db.rollback()
    return list(db.scalars(select(OnlineHold.status).order_by(OnlineHold.created_at)))


def test_goods_in_stock_arrive_with_price_size_and_photo(shop: Api, shelf: FakeOnline) -> None:
    online.run_once()

    seen = products(shop)
    assert seen.keys() == {"Sunlight Soap", "Nail Polish 8ml - Red"}
    soap = seen["Sunlight Soap"]
    assert (soap["shop_price"], soap["mrp"], soap["stock_qty"]) == ("80.00", "100.00", 10)
    assert (soap["size_text"], soap["is_online"]) == ("100 g", True)
    assert soap["photo_url"].startswith("/media/")
    assert seen["Nail Polish 8ml - Red"]["size_text"] == ""


def test_a_new_round_follows_price_stock_and_photo(
    admin: Api, shop: Api, shelf: FakeOnline
) -> None:
    online.run_once()
    first = products(shop)["Sunlight Soap"]
    shelf.price = "82.50"
    shelf.stock = {SOAP: 7, RED: 0, BLUE: 3}

    assert online.run_once()["photos"] == 0  # the same photo is not copied again
    seen = products(shop)
    assert seen.keys() == {"Sunlight Soap", "Nail Polish 8ml - Blue"}  # sold out = not shown
    assert (seen["Sunlight Soap"]["shop_price"], seen["Sunlight Soap"]["stock_qty"]) == ("82.50", 7)
    assert "Nail Polish 8ml - Red" in products(admin)

    shelf.photo_url = "https://online.test/soap-2.webp"
    assert online.run_once()["photos"] == 1
    assert products(shop)["Sunlight Soap"]["photo_url"] != first["photo_url"]
    check_books(admin)


def test_an_order_takes_the_goods_online_too(
    admin: Api, shop: Api, shelf: FakeOnline, db: Session
) -> None:
    own = add_product(admin, "Our own rice", stock=5)
    online.run_once()

    order = place(shop, (products(shop)["Sunlight Soap"], 6), (own, 2))

    assert shelf.stock[SOAP] == 4
    assert shelf.orders == {order["id"]: {SOAP: 6}}  # our own goods are not Online's
    assert products(shop)["Sunlight Soap"]["stock_qty"] == 4
    deliver(admin, order, payment="full")
    online.run_once()
    assert (shelf.stock[SOAP], holds(db)) == (4, ["taken"])
    check_books(admin)


def test_a_cancelled_order_gives_everything_back(
    admin: Api, shop: Api, shelf: FakeOnline, db: Session
) -> None:
    online.run_once()
    order = place(shop, (products(shop)["Sunlight Soap"], 6))

    admin("POST", f"/orders/{order['id']}/cancel")
    online.run_once()

    assert (shelf.stock[SOAP], holds(db)) == (10, ["returned"])
    assert products(shop)["Sunlight Soap"]["stock_qty"] == 10
    check_books(admin)


@pytest.mark.parametrize(("back", "left", "state"), [(True, 9, "returned"), (False, 6, "taken")])
def test_goods_not_delivered_go_back_only_when_asked(
    admin: Api, shop: Api, shelf: FakeOnline, db: Session, back: bool, left: int, state: str
) -> None:
    online.run_once()
    order = place(shop, (products(shop)["Sunlight Soap"], 4))
    item = {"item_id": order["items"][0]["id"], "qty": 1, "return_rest_to_stock": back}

    deliver(admin, order, items=[item])
    online.run_once()

    assert (shelf.stock[SOAP], holds(db)) == (left, [state])
    assert products(shop)["Sunlight Soap"]["stock_qty"] == left
    check_books(admin)


def test_online_has_the_last_word(admin: Api, shop: Api, shelf: FakeOnline, db: Session) -> None:
    online.run_once()
    soap, red = (products(shop)[name] for name in ("Sunlight Soap", "Nail Polish 8ml - Red"))
    shelf.stock.update({SOAP: 2, RED: 0})  # sold there a moment ago

    refused = place(shop, (soap, 5), (red, 1), status=409)["detail"]

    assert refused["code"] == "cart_problems"
    assert {item.pop("product_id"): item for item in refused["items"]} == {
        soap["id"]: {"reason": "not_enough_stock", "stock_qty": 2},
        red["id"]: {"reason": "unavailable"},
    }
    assert (db.scalar(select(Order.id)), holds(db)) == (None, [])
    check_books(admin)


def test_goods_of_an_order_that_was_never_saved_go_back(
    admin: Api, shop: Api, shelf: FakeOnline, db: Session
) -> None:
    online.run_once()
    soap = products(shop)["Sunlight Soap"]
    shelf.lose_answers = True  # Online takes the goods, but nobody hears it

    refused = place(shop, (soap, 6), status=409)

    assert refused["detail"]["code"] == "online_unavailable"
    assert (shelf.stock[SOAP], holds(db), db.scalar(select(Order.id))) == (4, ["returning"], None)
    shelf.lose_answers = False
    online.run_once()
    assert (shelf.stock[SOAP], holds(db)) == (10, ["returned"])
    assert products(shop)["Sunlight Soap"]["stock_qty"] == 10
    check_books(admin)


def test_goods_taken_before_a_crash_go_back(shelf: FakeOnline, db: Session) -> None:
    online.take(uuid.uuid4(), [online.line_for(SOAP, 6)])  # and then the API stopped

    online.run_once()
    assert (shelf.stock[SOAP], holds(db)) == (4, ["taking"])  # too early: it may be on its way
    db.execute(update(OnlineHold).values(created_at=datetime.now(UTC) - timedelta(minutes=5)))
    db.commit()
    online.run_once()
    assert (shelf.stock[SOAP], holds(db)) == (10, ["returned"])


def test_slow_photos_wait_for_the_next_round(
    shop: Api, shelf: FakeOnline, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(online, "PHOTO_SECONDS", -1)
    assert online.run_once()["photos"] == 0
    assert products(shop)["Sunlight Soap"]["stock_qty"] == 10


def test_a_cancel_waits_while_online_is_down(
    admin: Api, shop: Api, shelf: FakeOnline, db: Session
) -> None:
    online.run_once()
    order = place(shop, (products(shop)["Sunlight Soap"], 6))
    shelf.down = True

    admin("POST", f"/orders/{order['id']}/cancel")
    assert (shelf.stock[SOAP], holds(db)) == (4, ["returning"])
    with pytest.raises(online.OnlineProblem):
        online.run_once()

    shelf.down = False
    online.run_once()
    online.run_once()
    assert (shelf.stock[SOAP], holds(db)) == (10, ["returned"])
    check_books(admin)


def test_an_order_whose_goods_went_back_is_not_saved(
    shop: Api, shelf: FakeOnline, db: Session, monkeypatch: pytest.MonkeyPatch
) -> None:
    online.run_once()
    take = online.take

    def slow_take(order_id: uuid.UUID, lines: list[dict]) -> None:
        take(order_id, lines)
        db.execute(update(OnlineHold).values(status="returning"))
        db.commit()

    monkeypatch.setattr(online, "take", slow_take)

    place(shop, (products(shop)["Sunlight Soap"], 6), status=409)

    assert db.scalar(select(Order.id)) is None


def test_an_empty_catalog_does_not_empty_the_shop(
    shop: Api, shelf: FakeOnline, monkeypatch: pytest.MonkeyPatch
) -> None:
    online.run_once()
    monkeypatch.setattr(shelf, "catalog", list)

    with pytest.raises(online.OnlineProblem):
        online.run_once()

    assert len(products(shop)) == 2


def test_the_admin_can_hide_online_goods_but_not_change_them(
    admin: Api, shop: Api, shelf: FakeOnline
) -> None:
    online.run_once()
    soap = products(admin)["Sunlight Soap"]
    path = f"/products/{soap['id']}"

    refused = admin("PATCH", path, 409, json={"shop_price": "1.00"})
    assert refused["detail"]["code"] == "managed_online"
    change_stock(admin, soap, 5, 409)
    admin("PUT", f"{path}/photo", 409, files={"file": b"x"})
    admin("PATCH", path, json={"is_active": False})
    online.run_once()

    assert "Sunlight Soap" not in products(shop)
    assert products(admin)["Sunlight Soap"]["is_active"] is False


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("Munchee Cheese Cracker 200g", ("Munchee Cheese Cracker", "200", "g")),
        ("Necto 1.5L", ("Necto", "1.5", "l")),
        ("Nestomalt 400g (box)", ("Nestomalt 400g (box)", None, None)),
        ("Soap 3x100g", ("Soap 3x100g", None, None)),
        ("3 Pcs Razor Set", ("3 Pcs Razor Set", None, None)),
        ("Gingelly Rolls 10 Pieces", ("Gingelly Rolls 10 Pieces", None, None)),
    ],
)
def test_the_size_is_read_from_the_end_of_the_name(name: str, expected: tuple) -> None:
    got, value, unit = online.split_name({"name": name, "variant_name": None})

    assert (got, value and str(value), unit) == expected
