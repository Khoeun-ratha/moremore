# Learning Platform

A learning platform with three parts: a FastAPI backend on Firebase (Firestore + Firebase Auth +
Cloud Storage, project `more-more-a4ee3`), a Vue admin panel, and a Flutter mobile app. See [`PROCESS_FLOW.md`](PROCESS_FLOW.md) for how the system works end to end.

```
backend/   FastAPI service on Firebase — the API everything else talks to
firebase/  Firestore / Storage security rules (deploy with `firebase deploy --only firestore:rules,storage`)
admin/     Vue 3 admin panel (web) — manage courses, lessons, quizzes, users
mobile/    Flutter app — the learner-facing mobile experience
```

## Run everything (local, no Docker)

Each part runs in its own terminal. Start the backend first — the admin panel and mobile app both
need it running.

### 1. Backend (service)

Windows (Git Bash / this repo's default shell):

```bash
cd backend
python -m venv .venv
source .venv/Scripts/activate
pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0
```

macOS / Linux:

```bash
cd backend
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0
```

Serves the API at http://localhost:8000 (Swagger UI at `/docs`). Needs Firebase credentials in
`backend/.env`. See [backend/README.md](backend/README.md#firebase-setup-once) for the one-time setup,
or run with `DATA_BACKEND=memory` for a credential-free throwaway instance.
`--host 0.0.0.0` is what lets a physical phone on the same Wi-Fi reach it — with the uvicorn default
(`127.0.0.1`) only this machine can connect, so the mobile app's login/register would fail with a
connection error even though the backend is running fine.

Or with Docker:

```bash
cd backend
docker compose up --build
```

Full details: [`backend/README.md`](backend/README.md).

### 2. Admin panel (web)

```bash
cd admin
npm install
npm run dev
```

Opens at http://localhost:5173. Requires the backend running and an account with `role=admin`. Uses
the existing `admin/.env`.

Full details: [`admin/README.md`](admin/README.md).

### 3. Mobile app

Android emulator:

```bash
cd mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

iOS simulator / physical device on the same network:

```bash
cd mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=http://<your-host-ip>:8000/api/v1
```

Requires the backend running. A plain `flutter run` on an Android emulator also works with no
flags, since `API_BASE_URL` already defaults to the emulator alias.

Full details: [`mobile/README.md`](mobile/README.md).

## Notes

- There's no self-serve admin signup. Create the first super admin with
  `python backend/create_admin.py`, then promote others via the admin panel's Users page.
- The mobile app and admin panel are independent frontends against the same backend; either can run
  without the other, as long as the backend is up.
