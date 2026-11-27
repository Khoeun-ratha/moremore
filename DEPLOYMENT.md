# Deploying MoreMore

The backend runs on Firebase (project **more-more-a4ee3**) for data, accounts and files. The
FastAPI service itself is hosted on Render (free tier), and so is the admin panel.

## 1. Firebase (once)

Follow [backend/README.md → Firebase setup](backend/README.md#firebase-setup-once): create the
Firestore database, enable Email/Password sign-in, download a service-account key, copy the Web API
Key, and deploy the security rules (`firebase deploy --only firestore:rules,storage`).

Move the existing PostgreSQL data across once, keeping everyone's password:

```bash
cd backend
pip install -r requirements-migrate.txt
python migrate_to_firebase.py --source "postgresql://...?sslmode=require"
```

## 2. Render

1. In Render, **New → Blueprint**, then connect the repo. `render.yaml` defines
   `moremore-backend` and `moremore-admin`.
2. Fill in the secret values for **moremore-backend**:
   - `FIREBASE_CREDENTIALS_JSON`: paste the *entire contents* of the service-account JSON key
   - `FIREBASE_WEB_API_KEY`: from Project settings → General
   - `FIREBASE_STORAGE_BUCKET`: e.g. `more-more-a4ee3.firebasestorage.app` (or leave blank and
     set the three `CLOUDINARY_*` values to keep using Cloudinary)
3. **Apply.** There is no migration step on deploy, because Firestore is schemaless.

## 3. Verify

1. `https://moremore-backend.onrender.com/health` should return `{"status":"ok"}`.
2. `https://moremore-admin.onrender.com` should show the login page. Sign in with a migrated admin,
   or create one with `python create_admin.py`.

## Mobile app

```
flutter build apk --release --dart-define=API_BASE_URL=https://moremore-backend.onrender.com/api/v1
```

The app keeps calling the same REST API, so it needs no Firebase config files.
