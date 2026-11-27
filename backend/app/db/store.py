"""Document store used by every service — Firestore in production, an in-memory
dict for tests.

Documents are plain dicts. Every entity keeps the integer ``id`` it had in the
old SQL schema (allocated from a per-collection counter), so the REST API, the
admin panel and the mobile app keep using integer ids unchanged, and data
migrated from PostgreSQL keeps every relationship intact.

Queries here are deliberately simple — equality filters only, with sorting,
text search and pagination done in Python by the callers. Firestore therefore
never needs a composite index, and the platform's data volume (hundreds of
courses, not millions) keeps that cheap.
"""

from __future__ import annotations

import copy
import threading
from collections.abc import Iterable
from datetime import datetime, timezone
from typing import Any, Protocol

from app.core.config import settings


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class AlreadyExists(Exception):
    pass


class Store(Protocol):
    def get(self, coll: str, doc_id: str | int) -> dict | None: ...
    def get_many(self, coll: str, doc_ids: Iterable[str | int]) -> dict[str, dict]: ...
    def create(self, coll: str, doc_id: str | int, data: dict) -> dict: ...
    def set(self, coll: str, doc_id: str | int, data: dict) -> dict: ...
    def update(self, coll: str, doc_id: str | int, data: dict) -> None: ...
    def delete(self, coll: str, doc_id: str | int) -> None: ...
    def where(self, coll: str, **equals: Any) -> list[dict]: ...
    def all(self, coll: str) -> list[dict]: ...
    def delete_where(self, coll: str, **equals: Any) -> int: ...
    def next_id(self, coll: str) -> int: ...
    def set_counter(self, coll: str, value: int) -> None: ...


def _matches(doc: dict, equals: dict[str, Any]) -> bool:
    return all(doc.get(k) == v for k, v in equals.items())


class MemoryStore:
    def __init__(self) -> None:
        self._data: dict[str, dict[str, dict]] = {}
        self._counters: dict[str, int] = {}
        self._lock = threading.RLock()

    def reset(self) -> None:
        with self._lock:
            self._data.clear()
            self._counters.clear()

    def _coll(self, coll: str) -> dict[str, dict]:
        return self._data.setdefault(coll, {})

    def get(self, coll, doc_id):
        with self._lock:
            doc = self._coll(coll).get(str(doc_id))
            return copy.deepcopy(doc) if doc is not None else None

    def get_many(self, coll, doc_ids):
        with self._lock:
            c = self._coll(coll)
            return {str(i): copy.deepcopy(c[str(i)]) for i in set(map(str, doc_ids)) if str(i) in c}

    def create(self, coll, doc_id, data):
        with self._lock:
            c = self._coll(coll)
            if str(doc_id) in c:
                raise AlreadyExists(f"{coll}/{doc_id}")
            c[str(doc_id)] = copy.deepcopy(data)
            return copy.deepcopy(data)

    def set(self, coll, doc_id, data):
        with self._lock:
            self._coll(coll)[str(doc_id)] = copy.deepcopy(data)
            return copy.deepcopy(data)

    def update(self, coll, doc_id, data):
        with self._lock:
            c = self._coll(coll)
            if str(doc_id) not in c:
                raise KeyError(f"{coll}/{doc_id}")
            c[str(doc_id)].update(copy.deepcopy(data))

    def delete(self, coll, doc_id):
        with self._lock:
            self._coll(coll).pop(str(doc_id), None)

    def where(self, coll, **equals):
        with self._lock:
            return [copy.deepcopy(d) for d in self._coll(coll).values() if _matches(d, equals)]

    def all(self, coll):
        return self.where(coll)

    def delete_where(self, coll, **equals):
        with self._lock:
            c = self._coll(coll)
            keys = [k for k, d in c.items() if _matches(d, equals)]
            for k in keys:
                del c[k]
            return len(keys)

    def next_id(self, coll):
        with self._lock:
            self._counters[coll] = self._counters.get(coll, 0) + 1
            return self._counters[coll]

    def set_counter(self, coll, value):
        with self._lock:
            self._counters[coll] = value


class FirestoreStore:
    COUNTERS = "_counters"

    def __init__(self) -> None:
        from firebase_admin import firestore

        from app.core.firebase import get_app

        self._fs = firestore
        from app.core.config import settings

        self._db = firestore.client(get_app(), database_id=settings.FIREBASE_DATABASE_ID or None)

    def _ref(self, coll, doc_id):
        return self._db.collection(coll).document(str(doc_id))

    def get(self, coll, doc_id):
        snap = self._ref(coll, doc_id).get()
        return snap.to_dict() if snap.exists else None

    def get_many(self, coll, doc_ids):
        ids = list(set(map(str, doc_ids)))
        out: dict[str, dict] = {}
        for start in range(0, len(ids), 100):
            refs = [self._ref(coll, i) for i in ids[start : start + 100]]
            for snap in self._db.get_all(refs):
                if snap.exists:
                    out[snap.id] = snap.to_dict()
        return out

    def create(self, coll, doc_id, data):
        from google.api_core.exceptions import AlreadyExists as GAlreadyExists
        from google.api_core.exceptions import Conflict

        try:
            self._ref(coll, doc_id).create(data)
        except (GAlreadyExists, Conflict) as exc:
            raise AlreadyExists(f"{coll}/{doc_id}") from exc
        return data

    def set(self, coll, doc_id, data):
        self._ref(coll, doc_id).set(data)
        return data

    def update(self, coll, doc_id, data):
        from google.api_core.exceptions import NotFound

        try:
            self._ref(coll, doc_id).update(data)
        except NotFound as exc:
            raise KeyError(f"{coll}/{doc_id}") from exc

    def delete(self, coll, doc_id):
        self._ref(coll, doc_id).delete()

    def _query(self, coll, equals):
        from google.cloud.firestore_v1.base_query import FieldFilter

        query = self._db.collection(coll)
        items = list(equals.items())
        # Only the first equality filter runs server-side; the rest are applied
        # here. Keeps every query on a single-field index (no composite index
        # setup), and the first filter is always the selective one (user_id,
        # course_id, ...).
        if items:
            field, value = items[0]
            query = query.where(filter=FieldFilter(field, "==", value))
        return query, dict(items[1:])

    def where(self, coll, **equals):
        query, rest = self._query(coll, equals)
        docs = (snap.to_dict() for snap in query.stream())
        return [d for d in docs if _matches(d, rest)]

    def all(self, coll):
        return [snap.to_dict() for snap in self._db.collection(coll).stream()]

    def delete_where(self, coll, **equals):
        query, rest = self._query(coll, equals)
        refs = [snap.reference for snap in query.stream() if _matches(snap.to_dict(), rest)]
        for start in range(0, len(refs), 400):
            batch = self._db.batch()
            for ref in refs[start : start + 400]:
                batch.delete(ref)
            batch.commit()
        return len(refs)

    def next_id(self, coll):
        ref = self._db.collection(self.COUNTERS).document(coll)
        transaction = self._db.transaction()

        @self._fs.transactional
        def _increment(tx):
            snap = ref.get(transaction=tx)
            value = (snap.to_dict() or {}).get("value", 0) + 1 if snap.exists else 1
            tx.set(ref, {"value": value})
            return value

        return _increment(transaction)

    def set_counter(self, coll, value):
        self._db.collection(self.COUNTERS).document(coll).set({"value": value})


_store: Store | None = None
_store_lock = threading.Lock()


def get_store() -> Store:
    global _store
    if _store is None:
        with _store_lock:
            if _store is None:
                _store = MemoryStore() if settings.DATA_BACKEND == "memory" else FirestoreStore()
    return _store


def set_store(store: Store) -> None:
    global _store
    _store = store


def get_db() -> Store:
    """FastAPI dependency — kept under the old name so endpoint signatures read the same."""
    return get_store()
