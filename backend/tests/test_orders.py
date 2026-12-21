import uuid
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Order, StockMovement
from tests.conftest import Api, add_product, deliver, place, stock


def test_order_reserves_stock_and_keeps_its_price(admin: Api, shop: Api) -> None:
    soap = add_product(admin, stock=10, price="80.00")

    order = place(shop, (soap, 3), note="උදේ")
    admin("PATCH", f"/products/{soap['id']}", json={"shop_price": "95.00", "name": "New name"})

    assert stock(admin, soap) == 7
    saved = shop("GET", f"/orders/{order['id']}")
    assert (saved["status"], saved["total"], saved["note"]) == ("pending", "240.00", "උදේ")
    assert (saved["items"][0]["name"], saved["items"][0]["unit_price"]) == ("Soap", "80.00")


def test_cart_problems_refuse_the_whole_order(admin: Api, shop: Api) -> None:
    good, short, dear, hidden = (add_product(admin, name, stock=5) for name in "abcd")
    admin("PATCH", f"/products/{dear['id']}", json={"shop_price": "85.00"})
    admin("PATCH", f"/products/{hidden['id']}", json={"is_active": False})

    error = place(shop, (good, 1), (short, 6), (dear, 1), (hidden, 1), status=409)["detail"]

    assert error["code"] == "cart_problems"
    assert error["items"] == [
        {"product_id": short["id"], "reason": "not_enough_stock", "stock_qty": 5},
        {"product_id": dear["id"], "reason": "price_changed", "shop_price": "85.00"},
        {"product_id": hidden["id"], "reason": "unavailable"},
    ]
    assert stock(admin, good) == 5
    assert shop("GET", "/orders")["total"] == 0


def test_bad_carts_are_refused(admin: Api, shop: Api) -> None:
    soap = add_product(admin)

    place(shop, status=422)
    place(shop, (soap, 0), status=422)
    place(shop, (soap, 1), (soap, 1), status=422)
    place(admin, (soap, 1), status=403)


def test_only_one_shop_gets_the_last_item(admin: Api, new_shop: Callable[[str], Api]) -> None:
    soap = add_product(admin, stock=1)
    shops = [new_shop(f"shop{number}") for number in range(6)]

    def order(shop: Api) -> int:
        line = {"product_id": soap["id"], "qty": 1, "shop_price": "80.00"}
        body = {"client_request_id": str(uuid.uuid4()), "items": [line]}
        path = "/api/v1/orders"
        return shop.client.post(path, json=body, headers=shop.headers).status_code

    with ThreadPoolExecutor(len(shops)) as pool:
        results = sorted(pool.map(order, shops))

    assert results == [201] + [409] * 5
    assert stock(admin, soap) == 0


def test_carts_in_opposite_order_do_not_deadlock(
    admin: Api, new_shop: Callable[[str], Api]
) -> None:
    one, two = add_product(admin, "one", stock=100), add_product(admin, "two", stock=100)
    shops = [new_shop(f"shop{number}") for number in range(6)]

    def order(number: int) -> None:
        lines = [(one, 1), (two, 1)]
        place(shops[number], *(lines if number % 2 else reversed(lines)))

    with ThreadPoolExecutor(len(shops)) as pool:
        list(pool.map(order, range(len(shops))))

    assert (stock(admin, one), stock(admin, two)) == (94, 94)


def test_sending_the_same_order_twice_creates_one(admin: Api, shop: Api, db: Session) -> None:
    soap = add_product(admin, stock=10)
    request_id = str(uuid.uuid4())

    def send(_: int) -> str:
        return place(shop, (soap, 2), client_request_id=request_id)["id"]

    with ThreadPoolExecutor(4) as pool:
        ids = set(pool.map(send, range(4)))

    assert len(ids) == 1
    assert len(db.scalars(select(Order)).all()) == 1
    assert stock(admin, soap) == 8


def test_shops_see_only_their_own_orders(admin: Api, new_shop: Callable[[str], Api]) -> None:
    soap = add_product(admin)
    nimal, kamal = new_shop("nimal"), new_shop("kamal")
    order = place(nimal, (soap, 1))

    kamal("GET", f"/orders/{order['id']}", 404)
    params = {"shop_id": nimal.user["id"]}
    assert kamal("GET", "/orders", params=params)["total"] == 0
    assert admin("GET", "/orders", params=params)["items"][0]["shop_name"] == "nimal stores"


def test_cancelling_returns_the_stock_once(admin: Api, shop: Api, db: Session) -> None:
    soap = add_product(admin, stock=10)
    order = place(shop, (soap, 4))
    path = f"/orders/{order['id']}/cancel"

    shop("POST", path, 403)
    cancelled = admin("POST", path)

    assert cancelled["status"] == "cancelled"
    assert cancelled["cancelled_at"]
    assert admin("POST", path, 409)["detail"] == {"code": "order_closed", "status": "cancelled"}
    assert stock(admin, soap) == 10
    reasons = db.scalars(select(StockMovement.reason).order_by(StockMovement.created_at)).all()
    assert reasons == ["initial", "order", "cancel"]


def test_delivered_order_cannot_be_cancelled(admin: Api, shop: Api) -> None:
    order = place(shop, (add_product(admin), 1))
    deliver(admin, order)

    admin("POST", f"/orders/{order['id']}/cancel", 409)


def test_orders_are_filtered_and_newest_first(admin: Api, shop: Api) -> None:
    soap = add_product(admin)
    first, second, third = (place(shop, (soap, 1)) for _ in range(3))
    deliver(admin, second)

    pending = admin("GET", "/orders", params={"status": "pending"})

    assert [order["id"] for order in pending["items"]] == [third["id"], first["id"]]
    assert pending["total"] == 2
