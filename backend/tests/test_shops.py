import uuid
from collections.abc import Callable

import pytest
from fastapi.testclient import TestClient

from tests.conftest import SHOP_PASSWORD, Api


def test_shops_cannot_use_admin_endpoints(shop: Api) -> None:
    shop("GET", "/shops", 403)
    shop("POST", "/shops", 403, json={})
    shop("PATCH", f"/shops/{shop.user['id']}", 403, json={"shop_name": "Mine"})


def test_admin_creates_edits_and_finds_shops(admin: Api, new_shop: Callable[[str], Api]) -> None:
    nimal = new_shop("nimal").user["id"]
    new_shop("kamal")

    changed = admin("PATCH", f"/shops/{nimal}", json={"shop_name": "නිමල් ස්ටෝර්ස්", "phone": "071"})

    assert changed["shop_name"] == "නිමල් ස්ටෝර්ස්"
    assert admin("GET", "/shops")["total"] == 2
    found = admin("GET", "/shops", params={"search": "නිමල්"})
    assert [shop["id"] for shop in found["items"]] == [nimal]


@pytest.mark.parametrize(
    ("change", "status", "code"),
    [
        ({"username": "NIMAL"}, 409, "username_taken"),
        ({"username": "a b"}, 422, "bad_username"),
        ({"password": "abc"}, 422, "bad_password"),
    ],
)
def test_bad_new_shops_are_refused(
    admin: Api, shop: Api, change: dict, status: int, code: str
) -> None:
    body = {"username": "sunil", "password": SHOP_PASSWORD, "shop_name": "Sunil"} | change

    assert admin("POST", "/shops", status, json=body)["detail"]["code"] == code


def test_disabling_a_shop_logs_it_out(client: TestClient, admin: Api, shop: Api) -> None:
    admin("PATCH", f"/shops/{shop.user['id']}", json={"is_active": False})

    shop("GET", "/auth/me", 401)
    body = {"username": "nimal", "password": SHOP_PASSWORD}
    response = client.post("/api/v1/auth/login", json=body)
    assert response.json() == {"detail": {"code": "account_disabled"}}


def test_admin_resets_a_shop_password(client: TestClient, admin: Api, shop: Api) -> None:
    path = f"/shops/{shop.user['id']}/reset-password"
    admin("POST", path, 204, json={"password": "given-again"})

    shop("GET", "/auth/me", 401)
    Api(client, "nimal", "given-again")


def test_the_admin_account_is_not_a_shop(admin: Api) -> None:
    admin("PATCH", f"/shops/{admin.user['id']}", 404, json={"is_active": False})
    admin("GET", f"/shops/{uuid.uuid4()}", 404)
