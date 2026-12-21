from fastapi import APIRouter, Request
from pydantic import BaseModel
from sqlalchemy import select

from app.api.deps import CurrentSession, CurrentUser, Db
from app.api.errors import api_error
from app.api.schemas import Password, Text, UserOut
from app.core.security import verify_password
from app.models import User
from app.services.accounts import set_password
from app.services.login_limit import login_limiter
from app.services.sessions import start_session

router = APIRouter(prefix="/auth", tags=["auth"])


class LoginIn(BaseModel):
    username: Text
    password: Password


class LoginOut(BaseModel):
    token: str
    user: UserOut


class ChangePasswordIn(BaseModel):
    current_password: Password
    new_password: Password


@router.post("/login")
def login(body: LoginIn, request: Request, db: Db) -> LoginOut:
    username = body.username.strip().lower()
    address = request.client.host if request.client else ""
    if login_limiter.is_blocked(address, username):
        raise api_error(429, "too_many_attempts")

    user = db.scalar(select(User).where(User.username == username))
    if not verify_password(body.password, user.password_hash if user else None):
        login_limiter.record_failure(address, username)
        raise api_error(401, "wrong_login")
    login_limiter.clear(address, username)
    if not user.is_active:
        raise api_error(403, "account_disabled")

    token = start_session(db, user)
    db.commit()
    return LoginOut(token=token, user=UserOut.model_validate(user))


@router.post("/logout", status_code=204)
def logout(session: CurrentSession, db: Db) -> None:
    db.delete(session)
    db.commit()


@router.get("/me")
def me(user: CurrentUser) -> UserOut:
    return UserOut.model_validate(user)


@router.post("/change-password")
def change_password(body: ChangePasswordIn, user: CurrentUser, db: Db) -> LoginOut:
    """Every phone is logged out; the caller goes on with the new token."""
    if not verify_password(body.current_password, user.password_hash):
        raise api_error(400, "wrong_password")
    try:
        set_password(db, user, body.new_password)
    except ValueError as error:
        raise api_error(422, "bad_password") from error
    token = start_session(db, user)
    db.commit()
    return LoginOut(token=token, user=UserOut.model_validate(user))
