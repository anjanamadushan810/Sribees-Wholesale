from typing import Annotated

from fastapi import Depends, Query
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.api.errors import api_error
from app.core.db import get_db
from app.models import LoginSession, User
from app.services.sessions import find_session

Db = Annotated[Session, Depends(get_db)]


def current_session(
    db: Db,
    credentials: Annotated[
        HTTPAuthorizationCredentials | None, Depends(HTTPBearer(auto_error=False))
    ],
) -> LoginSession:
    session = find_session(db, credentials.credentials) if credentials else None
    if session is None:
        raise api_error(401, "login_required")
    return session


CurrentSession = Annotated[LoginSession, Depends(current_session)]


def current_user(session: CurrentSession) -> User:
    return session.user


CurrentUser = Annotated[User, Depends(current_user)]


def current_admin(user: CurrentUser) -> User:
    if user.role != "admin":
        raise api_error(403, "admin_only")
    return user


def current_shop(user: CurrentUser) -> User:
    if user.role != "shop":
        raise api_error(403, "shop_only")
    return user


CurrentAdmin = Annotated[User, Depends(current_admin)]
CurrentShop = Annotated[User, Depends(current_shop)]

Limit = Annotated[int, Query(ge=1, le=100)]
Offset = Annotated[int, Query(ge=0)]
