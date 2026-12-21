from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.core.security import hash_token, new_token
from app.models import LoginSession, User

SESSION_LIFETIME = timedelta(days=90)
RENEW_AFTER = timedelta(days=1)


def start_session(db: Session, user: User) -> str:
    now = datetime.now(UTC)
    db.execute(
        delete(LoginSession).where(LoginSession.user_id == user.id, LoginSession.expires_at < now)
    )
    token = new_token()
    db.add(
        LoginSession(
            user_id=user.id, token_hash=hash_token(token), expires_at=now + SESSION_LIFETIME
        )
    )
    return token


def find_session(db: Session, token: str) -> LoginSession | None:
    """Return the live session for a token, and keep it alive while it is used."""
    now = datetime.now(UTC)
    session = db.scalar(
        select(LoginSession)
        .join(LoginSession.user)
        .where(
            LoginSession.token_hash == hash_token(token),
            LoginSession.expires_at > now,
            User.is_active,
        )
    )
    if session and now - session.last_used_at > RENEW_AFTER:
        session.last_used_at = now
        session.expires_at = now + SESSION_LIFETIME
        db.commit()
    return session
