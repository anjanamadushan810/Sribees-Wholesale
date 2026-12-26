import argparse
import getpass
import sys
import time

from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError

from app.core.db import SessionLocal
from app.models import User
from app.services import online
from app.services.accounts import set_password


def reset_admin_password(password: str) -> str:
    with SessionLocal() as db:
        admin = db.scalar(select(User).where(User.role == "admin").order_by(User.created_at))
        if admin is None:
            raise ValueError("there is no admin yet; start the API once to create one")
        set_password(db, admin, password)
        db.commit()
        return admin.username


def sync_online(every: int | None) -> None:
    if not online.enabled():
        sys.exit("ONLINE_API_URL is not set.")
    while True:
        try:
            print("Synced with Sribees Online:", online.run_once(), flush=True)
        except (online.OnlineProblem, SQLAlchemyError) as error:
            if every is None:
                sys.exit(f"Not synced: {error}")
            print(f"Not synced: {error}", file=sys.stderr, flush=True)
        if every is None:
            return
        time.sleep(every)


def main() -> None:
    parser = argparse.ArgumentParser(prog="python -m app.cli")
    parser.add_argument("command", choices=["reset-admin-password", "sync-online"])
    parser.add_argument("--every", type=int, help="sync-online: again after this many seconds")
    args = parser.parse_args()
    if args.command == "sync-online":
        sync_online(args.every)
        return

    password = getpass.getpass("New admin password: ")
    if password != getpass.getpass("Again: "):
        sys.exit("The passwords do not match.")
    try:
        username = reset_admin_password(password)
    except ValueError as error:
        sys.exit(f"Not changed: {error}")
    print(f"Password changed for {username}.")


if __name__ == "__main__":
    main()
