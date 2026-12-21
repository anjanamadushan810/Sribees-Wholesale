import os
import tempfile
import uuid
from collections.abc import Callable, Iterator
from typing import Any

import pytest
from alembic.config import Config
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session

from alembic import command

if not (make_url(os.environ["DATABASE_URL"]).database or "").endswith("_test"):
    raise RuntimeError("Tests empty the database: DATABASE_URL must name one ending in _test")

ADMIN = {"username": "admin", "password": "admin-pass-1"}
os.environ["MEDIA_ROOT"] = tempfile.mkdtemp(prefix="wholesale-media-")
os.environ["ADMIN_USERNAME"] = ADMIN["username"]
os.environ["ADMIN_PASSWORD"] = ADMIN["password"]

from app.core.db import SessionLocal, engine  # noqa: E402
from app.main import app  # noqa: E402
from app.models import Base  # noqa: E402
from app.services.login_limit import login_limiter  # noqa: E402


@pytest.fixture(scope="session", autouse=True)
def tables() -> None:
    command.upgrade(Config("alembic.ini"), "head")


@pytest.fixture(autouse=True)
def empty_database(tables: None) -> None:
    names = ", ".join(table.name for table in Base.metadata.sorted_tables)
    with engine.begin() as connection:
        connection.execute(text(f"TRUNCATE {names}"))
    login_limiter.reset()


@pytest.fixture
def db() -> Iterator[Session]:
    with SessionLocal() as session:
        yield session


@pytest.fixture
def client() -> Iterator[TestClient]:
    with TestClient(app) as test_client:
        yield test_client


class Api:
    """Calls the API as one logged-in user."""

    def __init__(self, client: TestClient, username: str, password: str) -> None:
        response = client.post(
            "/api/v1/auth/login", json={"username": username, "password": password}
        )
        assert response.status_code == 200, response.text
        self.client = client
        self.user = response.json()["user"]
        self.headers = {"Authorization": f"Bearer {response.json()['token']}"}

    def __call__(self, method: str, path: str, status: int = 200, **kwargs: Any) -> Any:
        response = self.client.request(method, f"/api/v1{path}", headers=self.headers, **kwargs)
        assert response.status_code == status, response.text
        return response.json() if response.content else None


SHOP_PASSWORD = "shop-pass"


def add_product(admin: Api, name: str = "Soap", stock: int = 10, price: str = "80.00") -> dict:
    body = {
        "client_request_id": str(uuid.uuid4()),
        "name": name,
        "size_value": "100",
        "size_unit": "g",
        "shop_price": price,
        "mrp": "100.00",
        "stock_qty": stock,
    }
    return admin("POST", "/products", 201, json=body)


@pytest.fixture
def admin(client: TestClient) -> Api:
    return Api(client, **ADMIN)


@pytest.fixture
def new_shop(client: TestClient, admin: Api) -> Callable[[str], Api]:
    def create(username: str) -> Api:
        body = {"username": username, "password": SHOP_PASSWORD, "shop_name": f"{username} stores"}
        admin("POST", "/shops", 201, json=body)
        return Api(client, username, SHOP_PASSWORD)

    return create


@pytest.fixture
def shop(new_shop: Callable[[str], Api]) -> Api:
    return new_shop("nimal")


def place(shop: Api, *lines: tuple[dict, int], status: int = 201, **extra: Any) -> dict:
    """Order (product, quantity) pairs at the prices the shop was shown."""
    items = [
        {"product_id": product["id"], "qty": qty, "shop_price": product["shop_price"]}
        for product, qty in lines
    ]
    body = {"client_request_id": str(uuid.uuid4()), "items": items} | extra
    return shop("POST", "/orders", status, json=body)


def deliver(
    admin: Api, order: dict, *, status: int = 200, payment: str = "none", **extra: Any
) -> dict:
    items = [{"item_id": item["id"], "qty": item["qty_ordered"]} for item in order["items"]]
    body = {"items": items, "payment": payment} | extra
    return admin("POST", f"/orders/{order['id']}/deliver", status, json=body)


def change_stock(admin: Api, product: dict, change: int, status: int = 200) -> dict:
    body = {"client_request_id": str(uuid.uuid4()), "change": change}
    return admin("POST", f"/products/{product['id']}/stock", status, json=body)


def stock(admin: Api, product: dict) -> int:
    items = admin("GET", "/products", params={"include_inactive": True})["items"]
    return next(item["stock_qty"] for item in items if item["id"] == product["id"])
