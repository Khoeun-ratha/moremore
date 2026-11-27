"""Creates (or promotes) the first super admin — there is no self-serve admin signup.

Run from backend/, with the venv active and Firebase configured in .env:
    python create_admin.py --email you@example.com --phone +85512345678 --name "Your Name"
You'll be prompted for the password (or set FIRST_ADMIN_PASSWORD). An existing
account with that email is just promoted to super_admin.
"""

import argparse
import getpass

from app.core.config import settings
from app.db.store import get_store
from app.models import USERS
from app.models.user import UserRole
from app.schemas.user import UserCreate
from app.services.auth_service import find_user_by, register_user


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--email", default=settings.FIRST_ADMIN_EMAIL)
    parser.add_argument("--phone", default="")
    parser.add_argument("--name", default="Super Admin")
    args = parser.parse_args()
    if not args.email:
        parser.error("--email (or FIRST_ADMIN_EMAIL) is required")

    db = get_store()
    existing = find_user_by(db, email=args.email)
    if existing:
        db.update(USERS, existing["id"], {"role": UserRole.super_admin.value})
        print(f"Promoted {args.email} (id {existing['id']}) to super_admin.")
        return

    if not args.phone:
        parser.error("--phone is required when creating a new account")
    password = settings.FIRST_ADMIN_PASSWORD or getpass.getpass("Password (min 8 chars): ")
    user = register_user(
        db,
        UserCreate(email=args.email, phone=args.phone, password=password, full_name=args.name),
        role=UserRole.super_admin,
    )
    print(f"Created super_admin {user['email']} (id {user['id']}).")


if __name__ == "__main__":
    main()
