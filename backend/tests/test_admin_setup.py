import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.cli import reset_admin_password
from app.core.config import Settings
from app.core.security import verify_password
from app.main import app
from app.models import Product, User
from app.services.accounts import ensure_admin


def test_starting_twice_creates_one_admin(db: Session) -> None:
    for _ in range(2):
        with TestClient(app):
            pass

    assert db.scalar(select(func.count()).select_from(User)) == 1
    admin = db.scalars(select(User)).one()
    assert admin.role == "admin"
    assert verify_password("admin-pass-1", admin.password_hash)


def test_existing_admin_password_is_left_alone(db: Session) -> None:
    ensure_admin(db, "boss", "first-password")

    assert ensure_admin(db, "boss", "other-password") is False
    assert verify_password("first-password", db.scalars(select(User)).one().password_hash)


def test_start_fails_without_admin_details(db: Session) -> None:
    with pytest.raises(RuntimeError, match="ADMIN_USERNAME"):
        ensure_admin(db, "", "")


def test_short_admin_password_is_refused(db: Session) -> None:
    with pytest.raises(ValueError, match="at least 8"):
        ensure_admin(db, "boss", "short")


def test_reset_admin_password(db: Session) -> None:
    ensure_admin(db, "boss", "first-password")

    assert reset_admin_password("second-password") == "boss"

    db.expire_all()
    assert verify_password("second-password", db.scalars(select(User)).one().password_hash)


def test_database_refuses_negative_stock(db: Session) -> None:
    db.add(
        Product(name="Soap", size_value=100, size_unit="g", shop_price=80, mrp=100, stock_qty=-1)
    )
    with pytest.raises(IntegrityError):
        db.commit()


@pytest.mark.parametrize("scheme", ["postgres", "postgresql", "postgresql+psycopg"])
def test_plain_database_urls_are_accepted(scheme: str) -> None:
    settings = Settings(database_url=f"{scheme}://u:p@db.example/shop?sslmode=require")

    assert settings.database_url == "postgresql+psycopg://u:p@db.example/shop?sslmode=require"
