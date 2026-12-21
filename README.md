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

In development. `backend/` has only a health check so far, and `mobile/` shows
only the app name.

GitHub Actions checks each part on every push that changes it. The Mobile
workflow also builds a test APK: open a run and download
`sribees-wholesale-apk`.

## Run the backend

Needs Python 3.12.

```
cd backend
pip install -e ".[dev]"
uvicorn app.main:app --reload
```

`http://127.0.0.1:8000/health` should answer `{"status":"ok"}`. Run the tests
with `pytest`.

## Run the app

Needs Flutter 3.47.6 and an Android phone or emulator.

```
cd mobile
flutter run
```

## Secrets

Passwords, `.env` files, signing keys and Firebase service account keys must
never be committed.
