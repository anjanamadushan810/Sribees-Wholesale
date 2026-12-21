import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from typing import Annotated

from fastapi import Depends, FastAPI, HTTPException
from fastapi.staticfiles import StaticFiles
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.api import accounts, auth, bills, orders, payments, products, shops
from app.core.config import settings
from app.core.db import SessionLocal, get_db
from app.services.accounts import ensure_admin

logger = logging.getLogger("uvicorn.error")


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncIterator[None]:
    with SessionLocal() as db:
        if ensure_admin(db, settings.admin_username, settings.admin_password.get_secret_value()):
            logger.info("Created the first admin")
    yield


settings.media_root.mkdir(parents=True, exist_ok=True)

app = FastAPI(title="Sribees Wholesale API", lifespan=lifespan)
for module in (accounts, auth, bills, orders, payments, products, shops):
    app.include_router(module.router, prefix="/api/v1")
app.mount("/media", StaticFiles(directory=settings.media_root), name="media")


@app.get("/health")
def health(db: Annotated[Session, Depends(get_db)]) -> dict[str, str]:
    try:
        db.execute(text("SELECT 1"))
    except SQLAlchemyError as error:
        raise HTTPException(503, "database unavailable") from error
    return {"status": "ok"}
