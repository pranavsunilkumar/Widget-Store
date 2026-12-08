"""Sync v2: per-row last-write-wins with deletion records.

Rules
-----
* Every row carries `updated_at`, the app's own edit time. A pushed row is
  stored only if it is newer than the stored one; otherwise it is ignored.
* A deletion is stored as a tombstone with its own `deleted_at`. A row edited
  after it was deleted wins and removes the tombstone; an older row is ignored.
* `server_ts` is stamped by the server when a row is stored. Pull cursors use
  it (never the device clock), so a phone with a wrong clock cannot hide its
  changes from other devices.
* Nothing is ever replaced wholesale, so one device pushing a small or stale
  set can no longer wipe another device's data.
"""
import time
from typing import Dict, Iterable, List

from sqlalchemy.orm import Session

import models
import schemas

_CHUNK = 400  # keeps IN (...) lists well below database parameter limits

# How far before the client's cursor a pull looks, to cover pushes that were
# still committing when the previous pull ran. Longer than any push takes.
OVERLAP_MS = 5000

_KIND_MODEL = {
    "notebook": (models.SyncNotebook, "id"),
    "note": (models.SyncNote, "id"),
    "widget": (models.SyncWidget, "id"),
}


def now_ms() -> int:
    return int(time.time() * 1000)


def _existing(db: Session, model, uid: int, key_attr: str, keys: Iterable[str]) -> Dict[str, object]:
    keys = list(dict.fromkeys(keys))
    column = getattr(model, key_attr)
    found: Dict[str, object] = {}
    for i in range(0, len(keys), _CHUNK):
        part = keys[i:i + _CHUNK]
        for row in db.query(model).filter(model.user_id == uid, column.in_(part)):
            found[getattr(row, key_attr)] = row
    return found


def apply_push(db: Session, uid: int, payload: schemas.SyncPayload) -> Dict[str, int]:
    """Merges a push into the user's cloud copy. Caller commits or rolls back."""
    now = now_ms()
    stats = {"stored": 0, "ignored": 0, "deleted": 0}

    # Tombstones that could matter for anything in this payload.
    ids = [d.id for d in payload.deleted]
    ids += [n.id for n in payload.notebooks] + [n.id for n in payload.notes]
    ids += [w.id for w in payload.widgets] + [d.notebook_id for d in payload.docs]
    ids += [n.notebook_id for n in payload.notes]
    tomb: Dict[tuple, models.SyncTombstone] = {}
    unique_ids = list(dict.fromkeys(ids))
    for i in range(0, len(unique_ids), _CHUNK):
        for t in db.query(models.SyncTombstone).filter(
            models.SyncTombstone.user_id == uid,
            models.SyncTombstone.id.in_(unique_ids[i:i + _CHUNK]),
        ):
            tomb[(t.kind, t.id)] = t

    existing = {
        "notebook": _existing(db, models.SyncNotebook, uid, "id",
                              [n.id for n in payload.notebooks] + [d.id for d in payload.deleted if d.kind == "notebook"]),
        "note": _existing(db, models.SyncNote, uid, "id",
                          [n.id for n in payload.notes] + [d.id for d in payload.deleted if d.kind == "note"]),
        "widget": _existing(db, models.SyncWidget, uid, "id",
                            [w.id for w in payload.widgets] + [d.id for d in payload.deleted if d.kind == "widget"]),
        "doc": _existing(db, models.SyncDoc, uid, "notebook_id", [d.notebook_id for d in payload.docs]),
    }

    # 1. Deletions. A row edited after the deletion survives it.
    for d in payload.deleted:
        row = existing[d.kind].get(d.id)
        if row is not None and row.updated_at > d.deleted_at:
            stats["ignored"] += 1
            continue
        if row is not None:
            db.delete(row)
            existing[d.kind].pop(d.id, None)
            stats["deleted"] += 1
        if d.kind == "notebook":
            db.query(models.SyncNote).filter(
                models.SyncNote.user_id == uid, models.SyncNote.notebook_id == d.id
            ).delete(synchronize_session=False)
            db.query(models.SyncDoc).filter(
                models.SyncDoc.user_id == uid, models.SyncDoc.notebook_id == d.id
            ).delete(synchronize_session=False)
        t = tomb.get((d.kind, d.id))
        if t is None:
            t = models.SyncTombstone(user_id=uid, kind=d.kind, id=d.id, deleted_at=d.deleted_at, server_ts=now)
            db.add(t)
            tomb[(d.kind, d.id)] = t
        elif d.deleted_at > t.deleted_at:
            t.deleted_at = d.deleted_at
            t.server_ts = now

    def upsert(model, kind, items, key_attr, *, parent_attr=None, resurrect=True):
        for it in items:
            key = getattr(it, key_attr)
            updated = it.updated_at if it.updated_at is not None else getattr(it, "created_at", 0)

            if parent_attr is not None:
                pt = tomb.get(("notebook", getattr(it, parent_attr)))
                if pt is not None and pt.deleted_at >= updated:
                    stats["ignored"] += 1
                    continue
            own = tomb.get((kind, key)) if kind else None
            if own is not None:
                if own.deleted_at >= updated:
                    stats["ignored"] += 1
                    continue
                if resurrect:
                    db.delete(own)
                    tomb.pop((kind, key), None)

            data = it.model_dump()
            data["updated_at"] = updated
            row = existing[kind or "doc"].get(key)
            if row is None:
                row = model(user_id=uid, server_ts=now, **data)
                db.add(row)
                existing[kind or "doc"][key] = row
                stats["stored"] += 1
            elif updated > row.updated_at:
                for k, v in data.items():
                    setattr(row, k, v)
                row.server_ts = now
                stats["stored"] += 1
            else:
                stats["ignored"] += 1

    upsert(models.SyncNotebook, "notebook", payload.notebooks, "id")
    upsert(models.SyncNote, "note", payload.notes, "id", parent_attr="notebook_id")
    upsert(models.SyncWidget, "widget", payload.widgets, "id")
    upsert(models.SyncDoc, None, payload.docs, "notebook_id", parent_attr="notebook_id")
    return stats


def build_pull(db: Session, uid: int, since: int) -> schemas.SyncPullResponse:
    """Changes stored since the previous pull, plus a new cursor.

    The cursor is the server clock at the start of this pull, not the newest
    row, so a large batch pushed once is not sent again on every later pull.
    Rows from the last OVERLAP_MS before `since` are sent again so that a push
    that was still committing during the previous pull is never missed. The
    repeats are harmless: the app ignores rows that are not newer than its own.
    """
    cursor = now_ms()
    floor = max(since - OVERLAP_MS, 0)

    def fetch(model) -> List:
        return db.query(model).filter(model.user_id == uid, model.server_ts >= floor).all()

    notebooks, notes = fetch(models.SyncNotebook), fetch(models.SyncNote)
    widgets, docs = fetch(models.SyncWidget), fetch(models.SyncDoc)
    deleted = fetch(models.SyncTombstone)

    return schemas.SyncPullResponse(
        cursor=cursor,
        notebooks=[schemas.SyncNotebookItem.model_validate(r, from_attributes=True) for r in notebooks],
        notes=[schemas.SyncNoteItem.model_validate(r, from_attributes=True) for r in notes],
        widgets=[schemas.SyncWidgetItem.model_validate(r, from_attributes=True) for r in widgets],
        docs=[schemas.SyncDocItem.model_validate(r, from_attributes=True) for r in docs],
        deleted=[schemas.SyncDeletedItem(kind=t.kind, id=t.id, deleted_at=t.deleted_at) for t in deleted],
    )
