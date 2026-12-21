import random
import uuid
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from decimal import Decimal

import pytest

from tests.conftest import SHOP_PASSWORD, Api, add_product, deliver, place, stock


class Ledger:
    """Shortcuts for one shop's bills and payments."""

    def __init__(self, admin: Api, shop: Api) -> None:
        self.admin, self.shop = admin, shop
        self.product = add_product(admin, stock=1_000_000, price="1.00")

    def bill(self, amount: int, /, **delivery: object) -> dict:
        order = deliver(self.admin, place(self.shop, (self.product, amount)), **delivery)
        return self.read(order["bill"])

    def read(self, bill: dict) -> dict:
        return self.admin("GET", f"/bills/{bill['id']}")

    def pay(self, amount: str, **extra: object) -> dict:
        body = {"client_request_id": str(uuid.uuid4()), "amount": amount} | extra
        return self.admin("POST", f"/shops/{self.shop.user['id']}/payments", 201, json=body)

    def settle(self, bill: dict, amount: str, status: int = 200, **extra: object) -> dict:
        body = {"client_request_id": str(uuid.uuid4()), "amount": amount} | extra
        return self.admin("POST", f"/bills/{bill['id']}/settle", status, json=body)

    def void(self, payment_id: str, status: int = 200) -> dict:
        path = f"/payments/{payment_id}/void"
        return self.admin("POST", path, status, json={"reason": "වැරදි ගාණ"})

    @property
    def balance(self) -> str:
        return self.shop("GET", "/me/account")["balance"]


@pytest.fixture
def ledger(admin: Api, shop: Api) -> Ledger:
    return Ledger(admin, shop)


def state(bill: dict) -> tuple[str, str]:
    return bill["status"], bill["due"]


def test_lump_sum_pays_oldest_bills_then_one_bill_is_settled(ledger: Ledger) -> None:
    """The example from the plan: bills of 80,000 and 40,000, then 100,000 paid."""
    first, second = ledger.bill(80_000), ledger.bill(40_000)
    assert ledger.balance == "120000.00"

    ledger.pay("100000")

    assert state(ledger.read(first)) == ("paid", "0.00")
    assert state(ledger.read(second)) == ("partly_paid", "20000.00")
    assert ledger.balance == "20000.00"

    settled = ledger.settle(second, "20000")

    assert state(settled) == ("paid", "0.00")
    assert [payment["amount"] for payment in settled["payments"]] == ["20000.00", "20000.00"]
    assert ledger.balance == "0.00"


def test_settling_a_newer_bill_leaves_the_older_one(ledger: Ledger) -> None:
    old, new = ledger.bill(500), ledger.bill(300)

    ledger.settle(new, "300", paid_at="2026-01-05T10:30:00+05:30")

    assert state(ledger.read(old)) == ("unpaid", "500.00")
    paid = ledger.read(new)
    assert state(paid) == ("paid", "0.00")
    paid_at = datetime.fromisoformat(paid["payments"][0]["paid_at"])
    assert paid_at == datetime(2026, 1, 5, 5, 0, tzinfo=UTC)
    assert ledger.balance == "500.00"


def test_settling_needs_the_exact_amount_and_an_unpaid_bill(ledger: Ledger) -> None:
    bill = ledger.bill(500)
    ledger.pay("100")

    changed = ledger.settle(bill, "500", 409)
    assert changed["detail"] == {"code": "amount_changed", "due": "400.00"}
    ledger.settle(bill, "400")
    assert ledger.settle(bill, "400", 409)["detail"]["code"] == "bill_already_paid"


def test_extra_money_pays_the_next_bill(ledger: Ledger) -> None:
    ledger.bill(100)
    ledger.pay("250")
    assert ledger.balance == "-150.00"

    next_bill = ledger.bill(200)

    assert state(next_bill) == ("partly_paid", "50.00")
    assert ledger.balance == "50.00"


def test_full_payment_on_delivery_takes_off_the_credit(ledger: Ledger) -> None:
    ledger.pay("30")

    bill = ledger.bill(100, payment="full")

    assert [payment["amount"] for payment in bill["payments"]] == ["30.00", "70.00"]
    assert ledger.balance == "0.00"


def test_money_taken_on_delivery_goes_to_that_bill(ledger: Ledger) -> None:
    old = ledger.bill(100)

    new = ledger.bill(200, payment="partial", amount="150")

    assert state(ledger.read(old)) == ("unpaid", "100.00")
    assert state(new) == ("partly_paid", "50.00")
    assert ledger.balance == "150.00"


def test_voiding_brings_the_debt_back_and_keeps_history(ledger: Ledger) -> None:
    bill = ledger.bill(100)
    payment = ledger.pay("60")

    ledger.void(payment["id"])

    assert state(ledger.read(bill)) == ("unpaid", "100.00")
    assert ledger.balance == "100.00"
    entry = ledger.shop("GET", "/me/account")["items"][0]
    assert (entry["type"], entry["void_reason"]) == ("payment", "වැරදි ගාණ")
    assert ledger.void(payment["id"], 409)["detail"]["code"] == "already_voided"


def test_voiding_one_payment_uses_the_credit_of_another(ledger: Ledger) -> None:
    bill = ledger.bill(100)
    first = ledger.pay("40")
    second = ledger.pay("90")
    assert ledger.balance == "-30.00"

    ledger.void(first["id"])

    after = ledger.read(bill)
    assert state(after) == ("partly_paid", "10.00")
    assert [(p["payment_id"], p["amount"]) for p in after["payments"]] == [(second["id"], "90.00")]


def test_short_delivery_bills_what_was_given(admin: Api, shop: Api) -> None:
    soap = add_product(admin, "Soap", stock=10, price="80.00")
    milk = add_product(admin, "Milk", stock=10, price="50.00")
    order = place(shop, (soap, 10), (milk, 4))
    ids = {item["name"]: item["id"] for item in order["items"]}

    done = deliver(
        admin,
        order,
        items=[
            {"item_id": ids["Soap"], "qty": 7},
            {"item_id": ids["Milk"], "qty": 1, "return_rest_to_stock": True},
        ],
    )

    assert done["total"] == "610.00"
    assert shop("GET", "/me/account")["balance"] == "610.00"
    bill = shop("GET", f"/bills/{done['bill']['id']}")
    quantities = {i["name"]: (i["qty_ordered"], i["qty_delivered"]) for i in bill["items"]}
    assert quantities == {"Soap": (10, 7), "Milk": (4, 1)}
    # The missing soap does not exist, so it must not become orderable again.
    assert (stock(admin, soap), stock(admin, milk)) == (0, 9)


def test_bad_deliveries_change_nothing(admin: Api, shop: Api) -> None:
    order = place(shop, (add_product(admin), 2))
    item = order["items"][0]["id"]

    def refused(items: list[dict]) -> str:
        return deliver(admin, order, items=items, status=409)["detail"]["code"]

    assert refused([{"item_id": item, "qty": 3}]) == "more_than_ordered"
    assert refused([{"item_id": item, "qty": 0}]) == "nothing_delivered"
    assert refused([]) == "items_do_not_match"
    deliver(admin, order, payment="partial", status=422)
    deliver(shop, order, status=403)
    assert shop("GET", "/bills")["total"] == 0
    assert shop("GET", f"/orders/{order['id']}")["status"] == "pending"


def test_delivering_twice_at_once_makes_one_bill(admin: Api, shop: Api) -> None:
    order = place(shop, (add_product(admin), 1))
    body = {"items": [{"item_id": order["items"][0]["id"], "qty": 1}], "payment": "full"}
    path = f"/api/v1/orders/{order['id']}/deliver"

    def send(_: int) -> int:
        return admin.client.post(path, json=body, headers=admin.headers).status_code

    with ThreadPoolExecutor(4) as pool:
        assert sorted(pool.map(send, range(4))) == [200, 409, 409, 409]
    assert shop("GET", "/me/account")["total"] == 2


def test_sending_the_same_payment_twice_counts_once(ledger: Ledger) -> None:
    ledger.bill(500)
    request_id = str(uuid.uuid4())

    with ThreadPoolExecutor(4) as pool:
        list(pool.map(lambda _: ledger.pay("100", client_request_id=request_id), range(4)))

    assert ledger.balance == "400.00"


def test_repeating_a_settle_request_is_safe(ledger: Ledger) -> None:
    bill = ledger.bill(500)
    request_id = str(uuid.uuid4())

    for _ in range(2):
        assert state(ledger.settle(bill, "500", client_request_id=request_id)) == ("paid", "0.00")
    assert ledger.balance == "0.00"


def test_payment_date_cannot_be_in_the_future(ledger: Ledger) -> None:
    bill = ledger.bill(10)
    tomorrow = (datetime.now(UTC) + timedelta(days=1)).isoformat()

    assert ledger.settle(bill, "10", 422, paid_at=tomorrow)["detail"]["code"] == "date_in_future"


def test_old_debt_is_paid_first(admin: Api) -> None:
    body = {
        "username": "sunil",
        "password": SHOP_PASSWORD,
        "shop_name": "Sunil",
        "opening_balance": "5000",
    }
    created = admin("POST", "/shops", 201, json=body)
    assert created["balance"] == "5000.00"
    ledger = Ledger(admin, Api(admin.client, "sunil", SHOP_PASSWORD))
    bill = ledger.bill(100)

    ledger.pay("5000")

    unpaid = admin("GET", "/bills", params={"shop_id": created["id"], "status": "unpaid"})
    assert [item["id"] for item in unpaid["items"]] == [bill["id"]]
    paid = admin("GET", "/bills", params={"shop_id": created["id"], "status": "paid"})
    assert [item["kind"] for item in paid["items"]] == ["opening"]


def test_shops_cannot_see_or_change_others_money(
    admin: Api, new_shop: Callable[[str], Api]
) -> None:
    nimal, kamal = new_shop("nimal"), new_shop("kamal")
    ledger = Ledger(admin, nimal)
    bill = ledger.bill(100)
    payment = ledger.pay("10")
    money = {"client_request_id": str(uuid.uuid4()), "amount": "90"}

    kamal("GET", f"/bills/{bill['id']}", 404)
    assert kamal("GET", "/bills", params={"shop_id": nimal.user["id"]})["total"] == 0
    kamal("GET", f"/shops/{nimal.user['id']}/account", 403)
    nimal("POST", f"/bills/{bill['id']}/settle", 403, json=money)
    nimal("POST", f"/shops/{nimal.user['id']}/payments", 403, json=money)
    nimal("POST", f"/payments/{payment['id']}/void", 403, json={"reason": "x"})
    nimal("GET", "/admin/summary", 403)
    assert ledger.balance == "90.00"


def test_summary_and_shop_list_show_who_owes_most(
    admin: Api, new_shop: Callable[[str], Api]
) -> None:
    small, big, advance = (Ledger(admin, new_shop(name)) for name in ("small", "big", "advance"))
    small.bill(100)
    big.bill(900)
    advance.pay("50")
    place(small.shop, (small.product, 1))

    assert admin("GET", "/admin/summary") == {
        "pending_orders": 1,
        "total_debt": "1000.00",
        "shops_owing": 2,
    }
    shops = [(s["username"], s["balance"]) for s in admin("GET", "/shops")["items"]]
    assert shops == [("big", "900.00"), ("small", "100.00"), ("advance", "-50.00")]


@pytest.mark.parametrize("seed", range(4))
def test_account_always_adds_up(ledger: Ledger, seed: int) -> None:
    """After any mix of bills, payments and voids, every total must agree."""
    rng = random.Random(seed)  # noqa: S311
    expected = Decimal(0)
    active: dict[str, Decimal] = {}
    for _ in range(40):
        action = rng.choice(["bill", "bill", "pay", "settle", "void"])
        unpaid = ledger.admin("GET", "/bills", params={"status": "unpaid"})["items"]
        if action == "bill":
            amount = rng.randint(1, 500)
            ledger.bill(amount)
            expected += amount
        elif action == "pay":
            amount = Decimal(rng.randint(1, 90_000)) / 100
            active[ledger.pay(str(amount))["id"]] = amount
            expected -= amount
        elif action == "settle" and unpaid:
            bill = rng.choice(unpaid)
            known = {payment["payment_id"] for payment in ledger.read(bill)["payments"]}
            after = ledger.settle(bill, bill["due"])["payments"]
            new = next(p["payment_id"] for p in after if p["payment_id"] not in known)
            active[new] = Decimal(bill["due"])
            expected -= active[new]
        elif action == "void" and active:
            payment_id = rng.choice(sorted(active))
            ledger.void(payment_id)
            expected += active.pop(payment_id)

        bills = ledger.admin("GET", "/bills", params={"limit": 100})["items"]
        assert Decimal(ledger.balance) == expected
        assert all(Decimal(bill["due"]) >= 0 for bill in bills)
        # Unpaid bills are exactly the debt; with an advance there are none.
        assert sum(Decimal(bill["due"]) for bill in bills) == max(expected, Decimal(0))
