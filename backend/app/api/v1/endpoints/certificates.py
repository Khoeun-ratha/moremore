from fastapi import APIRouter, Depends, Query

from app.core.dependencies import get_current_user, get_db, require_admin
from app.core.exceptions import AppError
from app.db.store import Store
from app.models import CERTIFICATES, COURSES, USERS
from app.schemas.certificate import CertificateAdminOut, CertificateOut
from app.schemas.common import Page

router = APIRouter(prefix="/certificates", tags=["certificates"])


def _newest_first(certs: list[dict]) -> list[dict]:
    return sorted(certs, key=lambda c: (c["issued_at"], c["id"]), reverse=True)


def _to_admin_out(c: dict, users: dict, courses: dict) -> CertificateAdminOut:
    user, course = users[c["user_id"]], courses[c["course_id"]]
    return CertificateAdminOut(
        id=c["id"],
        course_id=c["course_id"],
        course_title=course["title"],
        user_id=c["user_id"],
        user_full_name=user["full_name"],
        user_email=user["email"],
        certificate_number=c["certificate_number"],
        issued_at=c["issued_at"],
    )


@router.get("", response_model=Page)
def list_certificates(
    q: str | None = Query(None, description="Search by certificate number, learner name/email, or course title"),
    user_id: int | None = None,
    course_id: int | None = None,
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=100),
    db: Store = Depends(get_db),
    _admin: dict = Depends(require_admin),
):
    users = {u["id"]: u for u in db.all(USERS)}
    courses = {c["id"]: c for c in db.all(COURSES)}
    certs = db.where(CERTIFICATES, user_id=user_id) if user_id else db.all(CERTIFICATES)
    certs = [c for c in certs if c["user_id"] in users and c["course_id"] in courses]
    if course_id:
        certs = [c for c in certs if c["course_id"] == course_id]
    if q:
        needle = q.lower()
        certs = [
            c for c in certs
            if needle in c["certificate_number"].lower()
            or needle in users[c["user_id"]]["full_name"].lower()
            or needle in users[c["user_id"]]["email"].lower()
            or needle in courses[c["course_id"]]["title"].lower()
        ]

    certs = _newest_first(certs)
    page_items = certs[(page - 1) * page_size : page * page_size]
    return Page(
        items=[_to_admin_out(c, users, courses) for c in page_items], total=len(certs), page=page, page_size=page_size
    )


@router.get("/me", response_model=list[CertificateOut])
def my_certificates(db: Store = Depends(get_db), user: dict = Depends(get_current_user)):
    certs = _newest_first(db.where(CERTIFICATES, user_id=user["id"]))
    courses = db.get_many(COURSES, {c["course_id"] for c in certs})
    return [
        CertificateOut(
            id=c["id"],
            course_id=c["course_id"],
            course_title=courses[str(c["course_id"])]["title"],
            certificate_number=c["certificate_number"],
            issued_at=c["issued_at"],
        )
        for c in certs
        if str(c["course_id"]) in courses
    ]


@router.get("/{certificate_id}", response_model=CertificateAdminOut)
def get_certificate(certificate_id: int, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    matches = db.where(CERTIFICATES, id=certificate_id)
    cert = matches[0] if matches else None
    user = db.get(USERS, cert["user_id"]) if cert else None
    course = db.get(COURSES, cert["course_id"]) if cert else None
    if cert is None or user is None or course is None:
        raise AppError(404, "Certificate not found")
    return _to_admin_out(cert, {user["id"]: user}, {course["id"]: course})
