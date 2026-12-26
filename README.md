# Sribees Wholesale

A mobile app for a wholesale business. Shop owners order goods from their
phones; the admin delivers them, records payments and keeps track of what each
shop owes.

## Parts

| Folder | What it is |
|---|---|
| `backend/` | API: Python 3.12, FastAPI, PostgreSQL |
| `mobile/` | Android app: Flutter, Sinhala and English |

The app talks only to the API, never directly to the database.

## Status

In development. `mobile/` has every screen except order notifications.

GitHub Actions checks each part on every push that changes it. To build an APK,
start the Mobile workflow by hand (Actions > Mobile > Run workflow), give the
address of the server and download `sribees-wholesale-apk` from the finished run.

## Run the backend

Needs Python 3.12 and a PostgreSQL 17 database.

```
cd backend
pip install -e ".[dev]"
cp .env.example .env        # then fill in the values
alembic upgrade head        # creates or updates the tables
uvicorn app.main:app --reload
```

The first start creates the admin from `ADMIN_USERNAME` and `ADMIN_PASSWORD`.
Later starts leave an existing admin alone. If the password is lost, run
`python -m app.cli reset-admin-password`.

`http://127.0.0.1:8000/health` answers `{"status":"ok"}` when the API can reach
the database. To move to another PostgreSQL server, change `DATABASE_URL`, run
`alembic upgrade head` and restart.

`pytest` empties the database it runs against, so it only accepts one whose name
ends in `_test`.

## Goods of Sribees Online

With `ONLINE_API_URL`, `ONLINE_TOKEN` and `ONLINE_BRANCH_ID` set, the shops order from the
stock of one Sribees Online branch:

- `python -m app.cli sync-online --every 60` copies the goods that are in stock. The shop
  price is what we paid for the newest delivery (Sribees Supply's base price).
- An order takes its goods from Online's stock before it is accepted. Cancelled goods, and
  goods that were not delivered, go back by themselves.
- Online decides the name, photo, price and stock. The admin can only hide such a product.

How it stays right when a connection is lost: `backend/app/services/online.py`.

## Production

`backend/deploy/` runs on the Sribees server beside Sribees Online, with its own database.
The app's server address is `https://api.sribeesonline.com/wholesale`.

## Run the app

Needs Flutter 3.47.6 and an Android phone or emulator.

```
cd mobile
flutter run --dart-define=API_BASE_URL=http://<this computer>:8000
```

## Secrets

Passwords, `.env` files, signing keys and Firebase service account keys must
never be committed.
