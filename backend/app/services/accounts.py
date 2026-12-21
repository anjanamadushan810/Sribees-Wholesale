import re

from sqlalchemy import delete, select, text
from sqlalchemy.orm import Session

from app.core.security import hash_password
from app.models import LoginSession, User

USERNAME_PATTERN = re.compile(r"[a-z0-9._-]{3,30}")
MIN_PASSWORD_LENGTH = {"admin": 8, "shop": 6}
_ADMIN_SETUP_LOCK = 7401


def normalize_username(username: str) -> str:
    username = username.strip().lower()
    if not USERNAME_PATTERN.fullmatch(username):
        raise ValueError("username must be 3 to 30 of: a-z 0-9 . _ -")
    return username


def set_password(db: Session, user: User, password: str) -> None:
    """Change the password and log the user out everywhere."""
    minimum = MIN_PASSWORD_LENGTH[user.role]
    if len(password) < minimum:
        raise ValueError(f"password must have at least {minimum} characters")
    user.password_hash = hash_password(password)
    if user.id is not None:
        db.execute(delete(LoginSession).where(LoginSession.user_id == user.id))


def ensure_admin(db: Session, username: str, password: str) -> bool:
    """Create the first admin. Does nothing when there is one already."""
    # Two API processes starting together must not both create an admin.
    db.execute(text("SELECT pg_advisory_xact_lock(:key)"), {"key": _ADMIN_SETUP_LOCK})
    if db.scalar(select(User.id).where(User.role == "admin").limit(1)):
        db.rollback()
        return False
    if not username or not password:
        raise RuntimeError("There is no admin yet. Set ADMIN_USERNAME and ADMIN_PASSWORD.")
    admin = User(username=normalize_username(username), role="admin")
    set_password(db, admin, password)
    db.add(admin)
    db.commit()
    return True
