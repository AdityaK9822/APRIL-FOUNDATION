"""Pure serializers shared by the API and its tests."""

from __future__ import annotations

import dataclasses
from datetime import datetime

from ..memory.base import SessionInfo


def event_to_dict(event) -> dict:
    payload = event.payload
    if dataclasses.is_dataclass(payload):
        payload = dataclasses.asdict(payload)
    timestamp = getattr(event, "timestamp", None)
    if isinstance(timestamp, datetime):
        timestamp = timestamp.isoformat()
    return {
        "type": event.event_type,
        "payload": payload,
        "timestamp": timestamp,
        "id": event.id,
    }


def session_payload(session_id: str, history: list[dict], metadata: dict | None = None) -> dict:
    meta = metadata or {}
    return {
        "session_id": session_id,
        "title": meta.get("title") or "",
        "pinned": bool(meta.get("pinned")),
        "archived": bool(meta.get("archived")),
        "messages": [
            {
                "role": row.get("role"),
                "content": row.get("content"),
                "created_at": row.get("timestamp") or row.get("created_at"),
            }
            for row in history
        ],
    }


def session_summary(row: dict) -> dict:
    """One list row: session stats flattened over its metadata."""
    metadata = row.get("metadata") or {}
    return {
        "id": row.get("id", ""),
        "created_at": row.get("created_at") or "",
        "last_message_at": row.get("last_message_at") or row.get("created_at") or "",
        "message_count": row.get("message_count") or 0,
        "title": metadata.get("title") or "",
        "pinned": bool(metadata.get("pinned")),
        "archived": bool(metadata.get("archived")),
    }


def session_info_to_dict(info: SessionInfo) -> dict:
    return {
        "id": info.id,
        "created_at": info.created_at,
        "metadata": info.metadata,
        "message_count": info.message_count,
    }
