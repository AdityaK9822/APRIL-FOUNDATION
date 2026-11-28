"""In-memory adapter for the memory seam; the offline floor."""

from __future__ import annotations

import json
from datetime import datetime

from .base import Memory, MemoryInput, SessionInfo, Turn, memory_hash


class InMemoryMemoryStore:
    """Dict-backed store. Same contract as SQLiteMemory, no disk."""

    def __init__(self):
        self._turns: list[dict] = []
        self._memories: dict[tuple[str, str], Memory] = {}
        self._sessions: dict[str, dict] = {}
        self._next_turn = 1
        self._next_memory = 1

    def ensure_session(self, session_id: str) -> None:
        self._sessions.setdefault(
            session_id,
            {
                "id": session_id,
                "created_at": datetime.now().isoformat(),
                "metadata": {},
            },
        )

    def remember(self, turn: Turn) -> int:
        self.ensure_session(turn.session_id)
        turn_id = self._next_turn
        self._next_turn += 1
        self._turns.append(
            {
                "id": turn_id,
                "session_id": turn.session_id,
                "role": turn.role,
                "content": turn.content,
                "timestamp": datetime.now().isoformat(),
                "processed": 0,
            }
        )
        return turn_id

    def recall(self, query: str, k: int = 10) -> list[Memory]:
        needle = query.lower()
        hits = [
            memory
            for memory in self._memories.values()
            if needle in json.dumps(memory.content, ensure_ascii=False).lower()
            or any(needle in tag.lower() for tag in memory.tags)
        ]
        return list(reversed(hits))[:k]

    def history(
        self, session_id: str, limit: int = 50, before_id: int | None = None
    ) -> list[dict]:
        rows = [
            turn
            for turn in self._turns
            if turn["session_id"] == session_id
            and (before_id is None or turn["id"] < before_id)
        ]
        return [dict(turn) for turn in rows[-limit:]]

    def session(self, session_id: str) -> SessionInfo | None:
        entry = self._sessions.get(session_id)
        if entry is None:
            return None
        rows = [turn for turn in self._turns if turn["session_id"] == session_id]
        return SessionInfo(
            id=session_id,
            created_at=entry["created_at"],
            metadata=dict(entry["metadata"]),
            message_count=len(rows),
        )

    def sessions(self, limit: int = 100, include_archived: bool = False) -> list[dict]:
        grouped: dict[str, dict] = {}
        for session_id, entry in self._sessions.items():
            grouped[session_id] = {
                "id": session_id,
                "created_at": entry["created_at"],
                "metadata": dict(entry["metadata"]),
                "message_count": 0,
            }
        for turn in self._turns:
            entry = grouped.get(turn["session_id"])
            if entry is None:
                continue
            entry["message_count"] += 1
            entry["last_message_at"] = turn["timestamp"]
        rows = sorted(
            grouped.values(),
            key=lambda row: row.get("last_message_at") or row["created_at"],
            reverse=True,
        )
        # A session exists only once it has a turn; empty ids are not listed.
        rows = [row for row in rows if row["message_count"] > 0]
        if not include_archived:
            rows = [row for row in rows if not row["metadata"].get("archived")]
        return rows[: max(1, int(limit))]

    def update_session_metadata(self, session_id: str, patch: dict) -> dict | None:
        entry = self._sessions.get(session_id)
        if entry is None:
            return None
        entry["metadata"].update(patch)
        return dict(entry["metadata"])

    def delete_session(self, session_id: str) -> tuple[int, int]:
        messages = len([turn for turn in self._turns if turn["session_id"] == session_id])
        self._turns = [turn for turn in self._turns if turn["session_id"] != session_id]
        existed = self._sessions.pop(session_id, None) is not None
        return messages, int(existed)

    def unprocessed(self, session_id: str | None = None) -> list[dict]:
        return [
            dict(turn)
            for turn in self._turns
            if not turn["processed"]
            and (session_id is None or turn["session_id"] == session_id)
        ]

    def mark_processed(self, ids: list[int]) -> None:
        wanted = set(ids)
        for turn in self._turns:
            if turn["id"] in wanted:
                turn["processed"] = 1

    def add_memory(self, memory: MemoryInput) -> int:
        key = (memory.memory_type, memory_hash(memory.memory_type, memory.content))
        existing = self._memories.get(key)
        if existing:
            return existing.id
        memory_id = self._next_memory
        self._next_memory += 1
        self._memories[key] = Memory(
            id=memory_id,
            memory_type=memory.memory_type,
            content=memory.content,
            confidence=memory.confidence,
            tags=memory.tags,
            created_at=datetime.now().isoformat(),
        )
        return memory_id
