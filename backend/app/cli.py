import argparse
import getpass
import sys

from sqlalchemy import select

from app.core.db import SessionLocal
from app.models import User
from app.services.accounts import set_password


def reset_admin_password(password: str) -> str:
    with SessionLocal() as db:
        admin = db.scalar(select(User).where(User.role == "admin").order_by(User.created_at))
        if admin is None:
            raise ValueError("there is no admin yet; start the API once to create one")
        set_password(db, admin, password)
        db.commit()
        return admin.username


def main() -> None:
    parser = argparse.ArgumentParser(prog="python -m app.cli")
    parser.add_argument("command", choices=["reset-admin-password"])
    parser.parse_args()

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
