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

In development. Neither folder exists yet; setup instructions will be added
with each part.

## Secrets

Passwords, `.env` files, signing keys and Firebase service account keys must
never be committed.
