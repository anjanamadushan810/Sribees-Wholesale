from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient
from sqlalchemy import update
from sqlalchemy.orm import Session

from app.models import LoginSession
from app.services.login_limit import MAX_FAILURES
from tests.conftest import ADMIN, SHOP_PASSWORD, Api


def login(client: TestClient, username: str, password: str) -> tuple[int, dict]:
    response = client.post("/api/v1/auth/login", json={"username": username, "password": password})
    return response.status_code, response.json()


def test_login_ignores_case_and_spaces_in_the_username(client: TestClient) -> None:
    status, body = login(client, " Admin ", ADMIN["password"])

    assert status == 200
    assert body["user"]["role"] == "admin"


def test_wrong_password_and_unknown_user_look_the_same(client: TestClient) -> None:
    wrong = login(client, "admin", "nope")

    assert wrong == login(client, "nobody", "nope")
    assert wrong == (401, {"detail": {"code": "wrong_login"}})


def test_too_many_wrong_passwords_are_blocked(client: TestClient) -> None:
    for _ in range(MAX_FAILURES):
        assert login(client, "admin", "nope")[0] == 401

    assert login(client, "admin", ADMIN["password"])[0] == 429


def test_requests_without_a_valid_token_are_refused(client: TestClient) -> None:
    assert client.get("/api/v1/auth/me").status_code == 401
    headers = {"Authorization": "Bearer made-up"}
    assert client.get("/api/v1/auth/me", headers=headers).status_code == 401


def test_logout_ends_the_session(admin: Api) -> None:
    admin("POST", "/auth/logout", 204)

    admin("GET", "/auth/me", 401)


def test_expired_session_is_refused(admin: Api, db: Session) -> None:
    db.execute(update(LoginSession).values(expires_at=datetime.now(UTC) - timedelta(seconds=1)))
    db.commit()

    admin("GET", "/auth/me", 401)


def test_using_the_app_extends_the_session(admin: Api, db: Session) -> None:
    now = datetime.now(UTC)
    db.execute(
        update(LoginSession).values(
            last_used_at=now - timedelta(days=2), expires_at=now + timedelta(days=1)
        )
    )
    db.commit()

    admin("GET", "/auth/me")

    db.expire_all()
    assert db.query(LoginSession).one().expires_at > now + timedelta(days=89)


def test_changing_password_logs_out_other_phones(client: TestClient, shop: Api) -> None:
    other_phone = Api(client, "nimal", SHOP_PASSWORD)

    body = {"current_password": SHOP_PASSWORD, "new_password": "new-pass"}
    result = shop("POST", "/auth/change-password", json=body)

    other_phone("GET", "/auth/me", 401)
    shop("GET", "/auth/me", 401)
    shop.headers = {"Authorization": f"Bearer {result['token']}"}
    shop("GET", "/auth/me")
    assert login(client, "nimal", SHOP_PASSWORD)[0] == 401
    assert login(client, "nimal", "new-pass")[0] == 200


def test_changing_password_needs_the_old_one_and_a_long_enough_new_one(shop: Api) -> None:
    wrong = {"current_password": "nope", "new_password": "new-pass"}
    short = {"current_password": SHOP_PASSWORD, "new_password": "abc"}

    assert shop("POST", "/auth/change-password", 400, json=wrong)["detail"]["code"] == (
        "wrong_password"
    )
    assert shop("POST", "/auth/change-password", 422, json=short)["detail"]["code"] == (
        "bad_password"
    )
