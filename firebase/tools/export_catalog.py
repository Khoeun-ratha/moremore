"""Builds the 30-course demo catalog (backend/seed_courses.py) in memory and
writes it to catalog.json, for seed-catalog.mjs to upload to Firestore.

Run from the repo root:  backend/.venv/Scripts/python firebase/tools/export_catalog.py
"""

import json
import os
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
os.environ["DATA_BACKEND"] = "memory"
os.chdir(ROOT / "backend")
sys.path.insert(0, str(ROOT / "backend"))

import seed_courses  # noqa: E402
from app.db.store import get_store  # noqa: E402

db = get_store()
db.set("users", "seed-admin", {"id": "seed-admin", "email": "seed@example.com", "role": "super_admin"})
seed_courses.main()


def plain(value):
    if isinstance(value, datetime):
        return {"__ts__": value.isoformat()}
    if isinstance(value, dict):
        return {k: plain(v) for k, v in value.items()}
    if isinstance(value, list):
        return [plain(v) for v in value]
    return value


out = {
    coll: [plain(d) for d in db.all(coll)]
    for coll in ("courses", "lessons", "quizzes")
}
out["counters"] = {coll: max((d["id"] for d in out[coll]), default=0) for coll in ("courses", "lessons", "quizzes")}
target = Path(__file__).with_name("catalog.json")
target.write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
print(f"wrote {target.name}: " + ", ".join(f"{k}={len(v)}" for k, v in out.items() if isinstance(v, list)))
