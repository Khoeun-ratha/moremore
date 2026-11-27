# Learning Platform — Backend API

FastAPI backend for a learning platform: courses containing lessons (video + PDF + text),
per-lesson quizzes with scoring, per-user progress, certificates, reviews, a practice game, and
learner feedback. The admin panel (`../admin`) and Flutter app (`../mobile`) both talk only to this
REST API.

## Stack

- FastAPI + Pydantic v2
- **Firebase** (project `more-more-a4ee3`), via the Firebase Admin SDK:
  - **Cloud Firestore** — all data (see the collection layout in `app/models/__init__.py`)
  - **Firebase Authentication** — accounts and passwords; the API's access token *is* a Firebase
    ID token
  - **Cloud Storage for Firebase** — uploaded videos/PDFs/images (falls back to Cloudinary when no
    bucket is configured)
- `slowapi` rate limiting on auth endpoints

Integer ids are kept for every entity (allocated from counters in Firestore's `_counters`
collection), so the API contract is unchanged from the old PostgreSQL version.

## Firebase setup (once)

1. In the [Firebase console](https://console.firebase.google.com/project/more-more-a4ee3):
   - **Build → Firestore Database → Create database** (production mode, any region near your users).
   - **Build → Authentication → Get started → Sign-in method → Email/Password → Enable.**
   - Optional: **Build → Storage → Get started** (needs the Blaze plan). Without it, uploads go to
     Cloudinary as before.
2. **Project settings → Service accounts → Generate new private key.** Save it as
   `backend/firebase-service-account.json` (git-ignored). Never commit it.
3. **Project settings → General → Web API Key**: copy it.
4. `cp .env.example .env` and fill in `FIREBASE_WEB_API_KEY` (and `FIREBASE_STORAGE_BUCKET` if you
   enabled Storage).
5. Deploy the security rules, which deny all direct client access because only the backend talks to
   Firebase: `firebase deploy --only firestore:rules,storage` from the repo root.
6. Create the first super admin: `python create_admin.py --email you@example.com --phone +855...`

## Run locally

```bash
python -m venv .venv
source .venv/Scripts/activate   # .venv/bin/activate on macOS/Linux
pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0
```

Swagger UI: http://localhost:8000/docs. With Docker: `docker compose up --build` (mounts
`firebase-service-account.json`).

No credentials yet? `DATA_BACKEND=memory uvicorn app.main:app --reload` runs the whole API on a
throwaway in-process store with fake auth. It's handy for UI work, and the data is lost on restart.

## Seed demo content / migrate old data

- `python seed_courses.py` replaces all course content with the 30-course demo catalog.
- `pip install -r requirements-migrate.txt && python migrate_to_firebase.py --source "<postgres url>"`
  copies the old SQL database (users with their bcrypt passwords, courses, quizzes, progress,
  certificates, reviews, feedback, game attempts) into Firebase, keeping every id. It refuses to run
  if Firestore already has users.

## Running tests

```bash
pytest                                   # in-memory store + fake auth (fast, no setup)

# Same suite against real Firestore + Firebase Auth behaviour, via the local emulators (needs Java):
firebase emulators:start --only auth,firestore --project demo-moremore   # in the repo root
USE_FIREBASE_EMULATORS=1 pytest
```

## Project layout

```
app/
  core/       config, Firebase init, auth provider (Firebase Auth / fake), dependencies, errors
  db/         document store: FirestoreStore (prod) and MemoryStore (tests)
  models/     collection names + enums
  schemas/    Pydantic request/response models
  api/v1/     routers per resource, aggregated in router.py
  services/   business logic (auth, catalog, quiz grading, progress, files, recommendations, ...)
  main.py     app factory
tests/        pytest suite
media/        shipped course cover art (served at /media)
```

## Auth flow

1. `POST /api/v1/auth/register` — creates the Firebase Auth account (uid = user id) + Firestore profile
2. `POST /api/v1/auth/login` — OAuth2 password form (email **or** phone) → `{access_token, refresh_token}`.
   The password is checked by Firebase Auth. `access_token` is a Firebase ID token (1 hour).
3. Send `Authorization: Bearer <access_token>`; the backend verifies it with the Admin SDK and
   reads the role from Firestore on every request, so role changes and disabling apply immediately.
4. `POST /api/v1/auth/refresh` — the refresh token is the backend's own opaque token (stored
   hashed in `sessions`). It rotates on every use, and the new ID token is minted via a Firebase
   custom token.
5. `POST /api/v1/auth/logout` revokes just that refresh token. A password reset or admin reset
   revokes every session.

Password reset by SMS code works as before (`forgot-password` → `verify-reset-code` →
`reset-password`); the new password is written to Firebase Auth.

Admin-only endpoints require `role=admin` or `role=super_admin`. Only a super admin can grant or
revoke admin roles, or manage existing admin accounts (`users.py::_require_super_admin_for_admin_target`).

## Notes

- Listing/search endpoints filter, sort and paginate in Python over a collection read. That is fine
  at this platform's size (hundreds of courses), and it means Firestore never needs composite indexes.
- Quiz questions and choices are embedded in their quiz document; quiz attempt answers are embedded
  in the attempt.
