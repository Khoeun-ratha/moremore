"""Hosting predeploy hook: serves backend/media (course covers, sample lesson
files) as static files at /media on Firebase Hosting."""

import shutil
from pathlib import Path

root = Path(__file__).resolve().parent.parent
target = root / "admin" / "dist" / "media"
if target.exists():
    shutil.rmtree(target)
shutil.copytree(root / "backend" / "media", target)
print("copied backend/media into admin/dist/media")
