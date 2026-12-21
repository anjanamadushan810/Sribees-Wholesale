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

GitHub Actions checks each part on every push that changes it. To build a test
APK, start the Mobile workflow by hand (Actions > Mobile > Run workflow) and
download `sribees-wholesale-apk` from the finished run. Without a server address
it builds a demo: example data and logins live inside the phone, and nothing is
sent anywhere. Never give a demo build to a real shop.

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

## Run the app

Needs Flutter 3.47.6 and an Android phone or emulator.

```
cd mobile
flutter run --flavor original --dart-define=API_BASE_URL=http://<this computer>:8000
flutter run --flavor demo --dart-define=DEMO=true   # without a server
```

## Secrets

Passwords, `.env` files, signing keys and Firebase service account keys must
never be committed.
