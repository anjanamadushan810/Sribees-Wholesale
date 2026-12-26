"""Products and stock that come from Sribees Online.

One stock: the goods a shop orders here are the goods on Sribees Online's shelf. Online
lists them with the price we bought them at, and every order takes its goods there before
it is accepted, so a unit is never sold twice. `stock_qty` here is a copy that the sync
renews; Online has the last word on every order.

An order and Online's stock are in two databases, so an `OnlineHold` with the order's id
follows the goods:

    taking     saved before Online is asked; the answer may get lost
    taken      saved together with the order
    returning  the goods must go back (cancelled, not delivered, or the order never came to be)
    returned   Online has them back

Online handles each order id once, so asking again is always safe. The sync worker finishes
whatever a crash or a lost connection left at `taking` or `returning`.
"""

import logging
import re
import time
import uuid
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from typing import Any

import httpx
from sqlalchemy import func, select, update
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.db import SessionLocal
from app.models import OnlineHold, Product
from app.services.photos import MAX_BYTES, delete_photo, save_photo
from app.services.stock import change_stock

logger = logging.getLogger("uvicorn.error")

GIVE_UP_AFTER = timedelta(minutes=2)  # far longer than an order waits for Online
PHOTO_SECONDS = 20  # a round; slow photos must not hold up prices and stock
SIZE_AT_END = re.compile(r"^(.*\S)\s*?[\s-](\d{1,5}(?:\.\d{1,2})?)\s?(kg|g|ml|l)$", re.IGNORECASE)


class OnlineProblem(Exception):
    """Online did not answer, or not in a way we understand."""


class OnlineShort(Exception):
    def __init__(self, stock: dict[str, int]) -> None:
        super().__init__("not enough stock")
        self.stock = stock


def enabled() -> bool:
    return bool(settings.online_api_url)


def key_of(item: dict[str, Any]) -> str:
    return f"{item['product_id']}:{item['variant_id'] or ''}"


def line_for(key: str, qty: int) -> dict[str, Any]:
    product_id, variant_id = key.split(":")
    return {"product_id": product_id, "variant_id": variant_id or None, "quantity": qty}


def new_client() -> httpx.Client:
    token = settings.online_token.get_secret_value()
    return httpx.Client(
        base_url=settings.online_api_url.rstrip("/"),
        headers={"Authorization": f"Bearer {token}"},
        timeout=httpx.Timeout(10, connect=5),
    )


def new_photo_client() -> httpx.Client:
    """Photos are public: this one never carries the token."""
    return httpx.Client(timeout=5, follow_redirects=True)


def _call(method: str, path: str, **kwargs: Any) -> httpx.Response:
    try:
        with new_client() as client:
            return client.request(method, f"/internal/wholesale{path}", **kwargs)
    except httpx.HTTPError as error:
        raise OnlineProblem(f"{path}: {type(error).__name__}") from error


def _order_body(order_id: uuid.UUID, lines: list[dict[str, Any]] | None) -> dict[str, Any]:
    return {"branch_id": str(settings.online_branch_id), "order_id": str(order_id), "lines": lines}


def take(order_id: uuid.UUID, lines: list[dict[str, Any]]) -> None:
    """Take an order's goods from Online's stock: all of them, or none."""
    with SessionLocal() as own:  # saved even if the order's own transaction is lost
        own.add(OnlineHold(id=order_id, status="taking"))
        own.commit()
    response = _call("POST", "/take", json=_order_body(order_id, lines))
    if response.status_code == 200:
        return
    detail = response.json().get("detail") if response.status_code == 409 else None
    if isinstance(detail, dict) and detail.get("reason") == "not_enough_stock":
        with SessionLocal() as own:  # Online took nothing
            own.delete(own.get_one(OnlineHold, order_id))
            own.commit()
        raise OnlineShort({key_of(item): item["stock"] for item in detail["items"]})
    raise OnlineProblem(f"take: {response.status_code}")


def confirm(db: Session, order_id: uuid.UUID) -> None:
    """The order is being saved: its goods are not given back any more."""
    changed = db.execute(
        update(OnlineHold)
        .where(OnlineHold.id == order_id, OnlineHold.status == "taking")
        .values(status="taken")
    )
    if changed.rowcount != 1:
        raise OnlineProblem("the goods were given back already")


def give_up(order_id: uuid.UUID) -> None:
    """The order is refused, but Online may have its goods: they go back in the next round."""
    with SessionLocal() as own:
        own.execute(
            update(OnlineHold)
            .where(OnlineHold.id == order_id, OnlineHold.status == "taking")
            .values(status="returning")
        )
        own.commit()


def give_back(db: Session, order_id: uuid.UUID, goods: dict[str, int] | None = None) -> None:
    """Note, in the caller's transaction, that goods go back. None means all of them."""
    lines = None if goods is None else [line_for(key, qty) for key, qty in goods.items()]
    db.execute(
        update(OnlineHold)
        .where(OnlineHold.id == order_id, OnlineHold.status == "taken")
        .values(status="returning", give_back=lines)
    )


def send_returns() -> int:
    """Tell Online about goods that go back. What fails stays for the next round."""
    with SessionLocal() as db:
        waiting = db.scalars(select(OnlineHold.id).where(OnlineHold.status == "returning")).all()
    done = 0
    for order_id in waiting:
        with SessionLocal() as db:
            hold = db.get(OnlineHold, order_id, with_for_update={"skip_locked": True})
            if hold is None or hold.status != "returning":
                continue
            try:
                response = _call("POST", "/return", json=_order_body(order_id, hold.give_back))
            except OnlineProblem as problem:
                logger.warning("Goods of order %s wait to go back: %s", order_id, problem)
                break
            if response.status_code != 200:
                logger.error(
                    "Online refused the goods of order %s: %s", order_id, response.status_code
                )
                continue
            hold.status = "returned"
            db.commit()
            done += 1
    return done


def drop_lost_orders() -> None:
    """Goods taken for an order that was never saved (a crash) go back."""
    with SessionLocal() as db:
        db.execute(
            update(OnlineHold)
            .where(
                OnlineHold.status == "taking",
                OnlineHold.created_at < datetime.now(UTC) - GIVE_UP_AFTER,
            )
            .values(status="returning")
        )
        db.commit()


def split_name(item: dict[str, Any]) -> tuple[str, Decimal | None, str | None]:
    """Online writes the size at the end of the name; here it has its own place."""
    if item["variant_name"]:
        return f"{item['name']} - {item['variant_name']}", None, None
    found = SIZE_AT_END.match(item["name"])
    if found and Decimal(found[2]) > 0:
        return found[1].rstrip(" -"), Decimal(found[2]), found[3].lower()
    return item["name"], None, None


def sync_products() -> dict[str, int]:
    """Copy names, prices and stock from Online. A product appears here when it is first in
    stock; whether shops may see it (`is_active`) stays the admin's choice."""
    response = _call("GET", "/catalog", params={"branch_id": str(settings.online_branch_id)})
    if response.status_code != 200:
        raise OnlineProblem(f"catalog: {response.status_code}")
    items = {
        key_of(item): item
        for item in response.json()["items"]
        if Decimal(item["mrp"]) > 0 and Decimal(item["purchase_price"]) > 0
    }
    if not items:
        raise OnlineProblem("catalog: empty")
    counts = {"new": 0, "in_stock": 0, "photos": 0}
    with SessionLocal() as db:
        rows = db.scalars(
            select(Product)
            .where(Product.online_key.is_not(None))
            .order_by(Product.id)  # the same order as in an order, so neither blocks the other
            .with_for_update()
        )
        known = {product.online_key: product for product in rows}
        for key, item in items.items():
            product = known.get(key)
            if product is None:
                if item["stock"] <= 0:
                    continue
                product = Product(online_key=key, stock_qty=0)
                counts["new"] += 1
            product.name, product.size_value, product.size_unit = split_name(item)
            product.shop_price = Decimal(item["purchase_price"])
            product.mrp = Decimal(item["mrp"])
            db.add(product)
            db.flush()
            change_stock(db, product, item["stock"] - product.stock_qty, "online", None)
            counts["in_stock"] += item["stock"] > 0
        for key, product in known.items():
            if key not in items:  # not sold there any more
                change_stock(db, product, -product.stock_qty, "online", None)
        db.commit()
    counts["photos"] = sync_photos({key: item["image_url"] for key, item in items.items()})
    return counts


def sync_photos(urls: dict[str, str | None]) -> int:
    with SessionLocal() as db:
        rows = db.execute(
            select(Product.id, Product.online_key, Product.online_photo_url)
            .where(Product.online_key.in_(urls))
            # so that a few broken photos cannot keep the others waiting for ever
            .order_by(func.random())
        ).all()
    copied = 0
    until = time.monotonic() + PHOTO_SECONDS
    with new_photo_client() as client:
        for product_id, key, copied_url in rows:
            url = urls[key]
            if not url or url == copied_url:
                continue
            if time.monotonic() > until:
                break  # the rest in the next round
            try:
                answer = client.get(url)
                answer.raise_for_status()
                if len(answer.content) > MAX_BYTES:
                    raise ValueError("photo too large")
                photo = save_photo(answer.content)
            except (httpx.HTTPError, ValueError) as error:
                logger.warning("No photo for product %s: %s", product_id, error)
                continue
            with SessionLocal() as db:
                product = db.get_one(Product, product_id, with_for_update=True)
                old, product.photo_path = product.photo_path, photo
                product.online_photo_url = url
                db.commit()
            delete_photo(old)
            copied += 1
    return copied


def run_once() -> dict[str, int]:
    drop_lost_orders()
    send_returns()
    return sync_products()
