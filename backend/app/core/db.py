from collections.abc import Iterator

from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker

from app.core.config import settings

# FastAPI runs up to 40 requests at once and an order needs two connections (its own and the
# one that saves its OnlineHold): with fewer, orders could wait for each other for ever.
engine = create_engine(settings.database_url, pool_pre_ping=True, pool_size=20, max_overflow=60)
SessionLocal = sessionmaker(engine, expire_on_commit=False)


def get_db() -> Iterator[Session]:
    with SessionLocal() as db:
        yield db
