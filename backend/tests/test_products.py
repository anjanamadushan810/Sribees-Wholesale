from io import BytesIO

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import StockMovement
from tests.conftest import Api, add_product


def picture(kind: str = "PNG", size: tuple[int, int] = (2000, 1000)) -> bytes:
    out = BytesIO()
    Image.new("RGB", size, "red").save(out, kind)
    return out.getvalue()


def names(page: dict) -> list[str]:
    return [item["name"] for item in page["items"]]


def test_product_is_returned_with_exact_prices(admin: Api, shop: Api) -> None:
    add_product(admin, "Milk powder", stock=5, price="1234.50")

    item = shop("GET", "/products")["items"][0]

    assert (item["shop_price"], item["mrp"], item["stock_qty"]) == ("1234.50", "100.00", 5)
    assert item["size_text"] == "100 g"
    assert item["photo_url"] is None


def test_search_finds_sinhala_and_english_words_in_any_order(admin: Api, shop: Api) -> None:
    for name in ("Sunlight Soap සබන්", "Lux Soap", "100% Coconut Oil"):
        add_product(admin, name)

    assert names(shop("GET", "/products", params={"search": "සබන්"})) == ["Sunlight Soap සබන්"]
    assert names(shop("GET", "/products", params={"search": "soap lux"})) == ["Lux Soap"]
    assert names(shop("GET", "/products", params={"search": "%"})) == ["100% Coconut Oil"]


def test_hidden_products_are_only_for_the_admin(admin: Api, shop: Api) -> None:
    product = add_product(admin)
    admin("PATCH", f"/products/{product['id']}", json={"is_active": False})

    everything = {"include_inactive": True}
    assert shop("GET", "/products", params=everything)["total"] == 0
    assert admin("GET", "/products")["total"] == 0
    assert admin("GET", "/products", params=everything)["total"] == 1


def test_shops_cannot_change_products(admin: Api, shop: Api) -> None:
    product = add_product(admin)

    shop("POST", "/products", 403, json={})
    shop("PATCH", f"/products/{product['id']}", 403, json={"shop_price": "1"})
    shop("POST", f"/products/{product['id']}/stock", 403, json={"change": 5})
    shop("PUT", f"/products/{product['id']}/photo", 403, files={"file": picture()})


@pytest.mark.parametrize("bad", [{"shop_price": "0"}, {"mrp": "1.999"}, {"size_unit": "box"}])
def test_bad_values_are_refused(admin: Api, bad: dict) -> None:
    product = add_product(admin)

    admin("PATCH", f"/products/{product['id']}", 422, json=bad)


def test_stock_changes_are_recorded_and_never_go_below_zero(admin: Api, db: Session) -> None:
    path = f"/products/{add_product(admin, stock=10)['id']}/stock"

    assert admin("POST", path, json={"change": 5})["stock_qty"] == 15
    assert admin("POST", path, json={"change": -3})["stock_qty"] == 12
    refused = admin("POST", path, 409, json={"change": -13})

    assert refused["detail"] == {"code": "not_enough_stock", "stock_qty": 12}
    movements = db.execute(
        select(StockMovement.reason, StockMovement.change).order_by(StockMovement.created_at)
    )
    assert [tuple(row) for row in movements] == [("initial", 10), ("adjust", 5), ("adjust", -3)]


@pytest.mark.parametrize("kind", ["JPEG", "PNG", "WEBP"])
def test_photo_is_shrunk_and_served(client: TestClient, admin: Api, kind: str) -> None:
    path = f"/products/{add_product(admin)['id']}/photo"

    url = admin("PUT", path, files={"file": picture(kind)})["photo_url"]

    with Image.open(BytesIO(client.get(url).content)) as saved:
        assert (saved.format, saved.size) == ("JPEG", (1000, 500))


def test_replacing_a_photo_deletes_the_old_file(client: TestClient, admin: Api) -> None:
    path = f"/products/{add_product(admin)['id']}/photo"
    old = admin("PUT", path, files={"file": picture()})["photo_url"]

    new = admin("PUT", path, files={"file": picture()})["photo_url"]

    assert client.get(old).status_code == 404
    assert client.get(new).status_code == 200


def test_bad_photos_are_refused_and_not_stored(admin: Api) -> None:
    path = f"/products/{add_product(admin)['id']}/photo"
    before = set(settings.media_root.iterdir())

    admin("PUT", path, 422, files={"file": b"not a photo"})
    admin("PUT", path, 422, files={"file": picture("GIF")})
    admin("PUT", path, 422, files={"file": picture()[:200]})
    admin("PUT", path, 413, files={"file": b"x" * (5 * 1024 * 1024 + 1)})

    assert set(settings.media_root.iterdir()) == before
