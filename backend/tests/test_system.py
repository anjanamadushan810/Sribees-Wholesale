"""Whole days of business, with an independent check of the books afterwards."""

import json
import random
import uuid
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal

import pytest
from sqlalchemy import text

from app.core.db import engine
from tests.books import check_books
from tests.conftest import SHOP_PASSWORD, Api, add_product, change_stock, deliver, place, stock


def pay(admin: Api, shop: Api, amount: str) -> dict:
    body = {"client_request_id": str(uuid.uuid4()), "amount": amount}
    return admin("POST", f"/shops/{shop.user['id']}/payments", 201, json=body)


def test_one_business_day_step_by_step(admin: Api, client) -> None:
    """Every number here was worked out by hand first."""
    rice = add_product(admin, "Rice", stock=100, price="215.50")
    oil = add_product(admin, "Oil", stock=20, price="820.75")
    body = {
        "username": "nimal",
        "password": SHOP_PASSWORD,
        "shop_name": "Nimal",
        "opening_balance": "15000.25",
    }
    admin("POST", "/shops", 201, json=body)
    nimal = Api(client, "nimal", SHOP_PASSWORD)

    # Morning: 12 x 215.50 + 5 x 820.75 = 2,586.00 + 4,103.75 = 6,689.75
    order = place(nimal, (rice, 12), (oil, 5))
    assert order["total"] == "6689.75"
    assert (stock(admin, rice), stock(admin, oil)) == (88, 15)
    assert nimal("GET", "/me/account")["balance"] == "15000.25"  # not a debt before delivery

    # Only 3 oil go out: 2,586.00 + 2,462.25 = 5,048.25, of which 1,000.00 is paid.
    ids = {item["name"]: item["id"] for item in order["items"]}
    done = deliver(
        admin,
        order,
        payment="partial",
        amount="1000",
        items=[
            {"item_id": ids["Rice"], "qty": 12},
            {"item_id": ids["Oil"], "qty": 3, "return_rest_to_stock": True},
        ],
    )
    assert done["total"] == "5048.25"
    assert (stock(admin, rice), stock(admin, oil)) == (88, 17)
    assert check_books(admin) == {"nimal": Decimal("19048.50")}

    # 16,000 pays the old debt of 15,000.25; the other 999.75 goes to the new bill.
    payment = pay(admin, nimal, "16000")
    bill = nimal("GET", f"/bills/{done['bill']['id']}")
    assert (bill["paid"], bill["due"]) == ("1999.75", "3048.50")
    assert check_books(admin) == {"nimal": Decimal("3048.50")}

    # That payment was a mistake: everything goes back.
    admin("POST", f"/payments/{payment['id']}/void", json={"reason": "wrong shop"})
    bill = nimal("GET", f"/bills/{done['bill']['id']}")
    assert (bill["paid"], bill["due"]) == ("1000.00", "4048.25")

    settle = {"client_request_id": str(uuid.uuid4()), "amount": "4048.25"}
    admin("POST", f"/bills/{bill['id']}/settle", json=settle)
    cancelled = place(nimal, (rice, 8))
    admin("POST", f"/orders/{cancelled['id']}/cancel")
    change_stock(admin, rice, -3)

    assert (stock(admin, rice), stock(admin, oil)) == (85, 17)
    assert check_books(admin) == {"nimal": Decimal("15000.25")}


class Business:
    """Does random work. Any answer that is neither success nor a clear refusal fails."""

    def __init__(self, admin: Api, shops: list[Api], products: list[dict]) -> None:
        self.admin, self.shops, self.products = admin, shops, products

    def send(self, who: Api, method: str, path: str, body: dict | None = None) -> dict | None:
        response = who.client.request(method, f"/api/v1{path}", headers=who.headers, json=body)
        assert response.status_code in (200, 201, 409), response.text
        return response.json() if response.status_code < 300 else None

    def order(self, rng: random.Random) -> None:
        shown = self.admin("GET", "/products", params={"limit": 100})["items"]
        lines = [
            {"product_id": p["id"], "qty": rng.randint(1, 9), "shop_price": p["shop_price"]}
            for p in rng.sample(shown, rng.randint(1, len(shown)))
        ]
        body = {"client_request_id": str(uuid.UUID(int=rng.getrandbits(128))), "items": lines}
        self.send(rng.choice(self.shops), "POST", "/orders", body)

    def close_order(self, rng: random.Random) -> None:
        pending = self.admin("GET", "/orders", params={"status": "pending"})["items"]
        if not pending:
            return
        order = rng.choice(pending)
        if rng.random() < 0.2:
            self.send(self.admin, "POST", f"/orders/{order['id']}/cancel")
            return
        items = [
            {
                "item_id": item["id"],
                "qty": rng.choice([item["qty_ordered"], rng.randint(0, item["qty_ordered"])]),
                "return_rest_to_stock": rng.random() < 0.5,
            }
            for item in order["items"]
        ]
        body = {"items": items, "payment": rng.choice(["full", "partial", "none"])}
        if body["payment"] == "partial":
            body["amount"] = f"{rng.randint(1, 500_000) / 100:.2f}"
        self.send(self.admin, "POST", f"/orders/{order['id']}/deliver", body)

    def receive(self, rng: random.Random) -> None:
        body = {
            "client_request_id": str(uuid.UUID(int=rng.getrandbits(128))),
            "amount": f"{rng.randint(1, 900_000) / 100:.2f}",
        }
        shop = rng.choice(self.shops)
        self.send(self.admin, "POST", f"/shops/{shop.user['id']}/payments", body)

    def settle(self, rng: random.Random) -> None:
        unpaid = self.admin("GET", "/bills", params={"status": "unpaid"})["items"]
        if unpaid:
            bill = rng.choice(unpaid)
            body = {
                "client_request_id": str(uuid.UUID(int=rng.getrandbits(128))),
                "amount": bill["due"],
            }
            self.send(self.admin, "POST", f"/bills/{bill['id']}/settle", body)

    def void(self, rng: random.Random) -> None:
        shop = rng.choice(self.shops)
        account = self.admin("GET", f"/shops/{shop.user['id']}/account")["items"]
        payments = [e for e in account if e["type"] == "payment" and not e["voided_at"]]
        if payments:
            path = f"/payments/{rng.choice(payments)['id']}/void"
            self.send(self.admin, "POST", path, {"reason": "mistake"})

    def change_product(self, rng: random.Random) -> None:
        path = f"/products/{rng.choice(self.products)['id']}"
        if rng.random() < 0.5:
            price = f"{rng.randint(1, 99_999) / 100:.2f}"
            self.send(self.admin, "PATCH", path, {"shop_price": price})
        else:
            body = {
                "client_request_id": str(uuid.UUID(int=rng.getrandbits(128))),
                "change": rng.randint(-10, 40),
            }
            self.send(self.admin, "POST", f"{path}/stock", body)

    def work(self, rng: random.Random) -> None:
        jobs = [self.order, self.close_order, self.receive]
        jobs += [self.settle, self.void, self.change_product]
        rng.choices(jobs, weights=[4, 4, 2, 1, 1, 2])[0](rng)


@pytest.fixture
def business(admin: Api, new_shop: Callable[[str], Api]) -> Business:
    products = [
        add_product(admin, f"product {n}", stock=60, price=f"{17 * n + 0.35:.2f}")
        for n in range(1, 7)
    ]
    return Business(admin, [new_shop(name) for name in ("nimal", "kamal", "sunil")], products)


@pytest.mark.parametrize("seed", range(8))
def test_books_agree_after_every_step_of_random_work(business: Business, seed: int) -> None:
    rng = random.Random(seed)  # noqa: S311
    for _ in range(60):
        business.work(rng)
        check_books(business.admin)


@pytest.mark.parametrize("seed", range(3))
def test_books_agree_when_everybody_works_at_the_same_time(business: Business, seed: int) -> None:
    def person(number: int) -> None:
        rng = random.Random(100 * seed + number)  # noqa: S311
        for _ in range(40):
            business.work(rng)

    with ThreadPoolExecutor(8) as pool:
        list(pool.map(person, range(8)))

    check_books(business.admin)
    with engine.connect() as connection:
        done = connection.scalar(text("SELECT count(*) FROM orders WHERE status = 'delivered'"))
    assert done > 0


def test_one_bill_settled_by_two_people_at_once_is_paid_once(admin: Api, shop: Api) -> None:
    order = deliver(admin, place(shop, (add_product(admin, price="100.00"), 5)))
    path = f"/api/v1/bills/{order['bill']['id']}/settle"

    def settle(_: int) -> int:
        body = {"client_request_id": str(uuid.uuid4()), "amount": "500.00"}
        return admin.client.post(path, json=body, headers=admin.headers).status_code

    with ThreadPoolExecutor(4) as pool:
        assert sorted(pool.map(settle, range(4))) == [200, 409, 409, 409]
    assert check_books(admin) == {"nimal": Decimal(0)}


def test_cancel_and_deliver_at_once_do_only_one(admin: Api, shop: Api) -> None:
    soap = add_product(admin, stock=10)
    for _ in range(5):
        order = place(shop, (soap, 1))
        items = [{"item_id": order["items"][0]["id"], "qty": 1}]
        calls = [("cancel", None), ("deliver", {"items": items, "payment": "none"})]

        def send(call: tuple[str, dict | None], order_id: str = order["id"]) -> int:
            path = f"/api/v1/orders/{order_id}/{call[0]}"
            return admin.client.post(path, json=call[1], headers=admin.headers).status_code

        with ThreadPoolExecutor(2) as pool:
            assert sorted(pool.map(send, calls)) == [200, 409]
    check_books(admin)


def test_strange_text_is_refused_or_stored_but_never_crashes(admin: Api) -> None:
    for name in ("'; DROP TABLE bills; --", "<script>", "🧼 සබන්", "%_\\"):
        body = {
            "client_request_id": str(uuid.uuid4()),
            "name": name,
            "size_value": "1",
            "size_unit": "kg",
            "shop_price": "1",
            "mrp": "1",
        }
        response = admin.client.post("/api/v1/products", json=body, headers=admin.headers)
        assert response.status_code in (201, 422), name
        found = admin("GET", "/products", params={"search": name})
        assert response.status_code == 422 or found["total"] == 1


@pytest.mark.parametrize("bad", ["\\u0000", "\\ud800"])
def test_text_that_cannot_be_stored_is_refused(admin: Api, shop: Api, bad: str) -> None:
    """A NUL character and half of an emoji, as they arrive in JSON."""
    soap = add_product(admin)
    sunil = {"username": "sunil", "password": "secret-1", "shop_name": "Sunil"}
    money = {"client_request_id": str(uuid.uuid4()), "amount": "1"}
    account = f"/shops/{shop.user['id']}"
    for method, path, body in (
        ("POST", "/auth/login", {"username": "a?b", "password": "secret-1"}),
        ("PATCH", f"/products/{soap['id']}", {"name": "a?b"}),
        ("POST", "/shops", sunil | {"username": "a?b"}),
        ("POST", "/shops", sunil | {"shop_name": "a?b"}),
        ("PATCH", account, {"address": "a?b"}),
        ("POST", f"{account}/payments", money | {"note": "a?b"}),
    ):
        response = admin.client.request(
            method,
            f"/api/v1{path}",
            content=json.dumps(body).replace("?", bad),
            headers=admin.headers | {"Content-Type": "application/json"},
        )
        assert response.status_code == 422, (path, body, response.text)
        assert "secret-1" not in response.text
    for path in ("/products", "/shops"):
        admin("GET", path, 422, params={"search": "a\x00b"})


def at_once(admin: Api, path: str, body: dict) -> set[int]:
    """Send one request six times at the same moment."""

    def send(_: int) -> int:
        url = f"/api/v1{path}"
        return admin.client.post(url, json=body, headers=admin.headers).status_code

    with ThreadPoolExecutor(6) as pool:
        return set(pool.map(send, range(6)))


def test_sending_the_same_stock_change_again_counts_once(admin: Api) -> None:
    soap = add_product(admin, stock=10)
    path = f"/products/{soap['id']}/stock"

    add = {"client_request_id": str(uuid.uuid4()), "change": 5}
    assert at_once(admin, path, add) == {200}
    assert stock(admin, soap) == 15

    # Nothing is left after the first one, so the second must not say "not enough".
    take_all = {"client_request_id": str(uuid.uuid4()), "change": -15}
    for _ in range(2):
        assert admin("POST", path, json=take_all)["stock_qty"] == 0

    # The same amount on purpose, with a new id, does count.
    for _ in range(2):
        change_stock(admin, soap, 5)
    assert stock(admin, soap) == 10
    check_books(admin)


def test_sending_the_same_new_product_again_creates_one(admin: Api) -> None:
    body = {
        "client_request_id": str(uuid.uuid4()),
        "name": "Soap",
        "size_value": "100",
        "size_unit": "g",
        "shop_price": "80",
        "mrp": "100",
        "stock_qty": 10,
    }
    assert at_once(admin, "/products", body) == {201}
    products = admin("GET", "/products")
    assert (products["total"], products["items"][0]["stock_qty"]) == (1, 10)
    check_books(admin)


def test_stock_changes_need_a_request_id(admin: Api) -> None:
    admin("POST", f"/products/{add_product(admin)['id']}/stock", 422, json={"change": 5})
