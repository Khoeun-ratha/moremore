from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    # --- Firebase -----------------------------------------------------------
    # Project that holds Firestore (data), Firebase Auth (accounts) and
    # Cloud Storage (uploads).
    FIREBASE_PROJECT_ID: str = "more-more-a4ee3"
    # Service-account credentials, either as a path to the downloaded JSON key
    # or as the raw JSON itself (handy for hosts like Render where you paste
    # secrets into an env var). Leave both blank to use Application Default
    # Credentials (e.g. on Cloud Run, or after `gcloud auth application-default login`).
    FIREBASE_CREDENTIALS_PATH: str = ""
    FIREBASE_CREDENTIALS_JSON: str = ""
    # Web API key (Project settings → General). Needed for the Auth REST
    # endpoints that check a password and exchange custom tokens.
    FIREBASE_WEB_API_KEY: str = ""
    # Cloud Storage bucket for uploads, e.g. "more-more-a4ee3.firebasestorage.app".
    # Leave blank to keep uploading to Cloudinary instead.
    FIREBASE_STORAGE_BUCKET: str = ""
    # Firestore database ID. This project's database is named "default"
    # (Firestore's usual unnamed one is "(default)").
    FIREBASE_DATABASE_ID: str = "default"

    # "firestore" in production; "memory" keeps everything in-process (tests,
    # quick local demos without credentials — data is lost on restart).
    DATA_BACKEND: str = "firestore"

    # Lifetime of the backend-issued refresh token (the access token is a
    # Firebase ID token, which Firebase always issues for 1 hour).
    REFRESH_TOKEN_EXPIRE_DAYS: int = 14

    CORS_ORIGINS: str = ""

    MEDIA_ROOT: str = "media"
    MAX_UPLOAD_SIZE_MB: int = 500

    # Legacy upload target, used only when FIREBASE_STORAGE_BUCKET is blank.
    CLOUDINARY_CLOUD_NAME: str = ""
    CLOUDINARY_API_KEY: str = ""
    CLOUDINARY_API_SECRET: str = ""

    FIRST_ADMIN_EMAIL: str = ""
    FIRST_ADMIN_PASSWORD: str = ""

    # Password reset OTP. When SMS_WEBHOOK_URL is blank, the code is logged
    # instead of texted — lets the flow work out of the box without an SMS provider.
    PASSWORD_RESET_TOKEN_EXPIRE_MINUTES: int = 10
    SMS_WEBHOOK_URL: str = ""
    SMS_WEBHOOK_TOKEN: str = ""

    @property
    def cors_origins_list(self) -> list[str]:
        return [origin.strip() for origin in self.CORS_ORIGINS.split(",") if origin.strip()]


settings = Settings()
