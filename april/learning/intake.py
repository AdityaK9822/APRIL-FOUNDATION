"""The intake gate: selective learning decides what evidence may enter the engine.

Two-layer admission, cheapest first: deterministic pre-gates (secrets,
unapproved public actions — the same machine checks the post-selection
checklist runs) refuse before any model is spent; the model judge only sees
evidence that already passed them, and its reply is parsed fail-closed — an
unparseable answer is a rejection, never a guess.

Lessons record the pattern, never verbatim private text: the pre-gates keep
credentials and unapproved outward actions out by construction.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from typing import Protocol, runtime_checkable

from ..llm import ChatReply, ChatRequest, Model
from . import judge as judge_mod

# What one judge call may see; transcripts are capped, not truncated mid-secret
# detection (the pre-gates run on the full text).
EVIDENCE_MAX = 8000

_MISSION = (
    "You are the intake gate for APRIL's learning engine. You receive one piece "
    "of conversation evidence and decide whether the engine may learn from it.\n"
    "Admit evidence that carries a reusable pattern: a working approach, a tool "
    "sequence worth repeating, a clear user preference, or a failure worth "
    "avoiding. Reject chit-chat, noise, and evidence whose lesson would be "
    "trivial.\n"
    'Answer with JSON only: {"admitted": true|false, "reason": "...", '
    '"tags": ["..."]}'
)

# Channel 2 asks a different question: raw data IS the input, so the chat
# criteria ("conversation pattern") would reject every dataset.
_MISSION_DATA = (
    "You are the intake gate for APRIL's learning engine. You receive data a "
    "user wants turned into a reusable workflow.\n"
    "Admit it when the data contains content a workflow can act on: records, "
    "exports, logs, schemas, examples, or a described task. Reject only empty, "
    "incoherent, or purely social content with nothing to automate.\n"
    'Answer with JSON only: {"admitted": true|false, "reason": "...", '
    '"tags": ["..."]}'
)

# Channel 3 asks about thinking itself: the trace must carry a reusable
# pattern of reasoning, not a restatement of the task.
_MISSION_REFLECTION = (
    "You are the intake gate for APRIL's learning engine. You receive a "
    "model's reasoning trace from a past turn.\n"
    "Admit it when the trace shows a reusable thinking pattern: effective "
    "tool ordering, a dead end avoided, an efficient verification, or a "
    "decision rule worth repeating. Reject noise, restatements of the task, "
    "and traces whose lesson would be trivial.\n"
    'Answer with JSON only: {"admitted": true|false, "reason": "...", '
    '"tags": ["..."]}'
)

_MISSIONS = {
    "session": _MISSION,
    "data": _MISSION_DATA,
    "reflection": _MISSION_REFLECTION,
}
_JSON = re.compile(r"\{.*\}", re.S)


@dataclass
class Admission:
    """One gate decision. `admitted` defaults to False: the gate fails closed."""

    session_id: str = ""
    admitted: bool = False
    reason: str = ""
    tags: list[str] = field(default_factory=list)


def pre_gate(evidence: str) -> Admission | None:
    """Deterministic refusals; None means the evidence may reach the model judge."""
    text = str(evidence or "")
    if not text.strip():
        return Admission(admitted=False, reason="empty evidence")
    secrets = judge_mod.secret_hits(text)
    if secrets:
        return Admission(
            admitted=False,
            reason="secrets in evidence: " + ", ".join(sorted(secrets)),
        )
    if judge_mod.public_action_hits(text) and not judge_mod.approved_marker(text):
        return Admission(admitted=False, reason="unapproved public action in evidence")
    return None


@runtime_checkable
class IntakeJudge(Protocol):
    def judge(
        self, evidence: str, *, session_id: str = "", kind: str = "session"
    ) -> Admission: ...


def _parse(text: str, session_id: str) -> Admission:
    """Fail-closed parse of the judge's JSON reply."""
    match = _JSON.search(str(text or ""))
    if match:
        try:
            data = json.loads(match.group(0))
            return Admission(
                session_id=session_id,
                admitted=bool(data.get("admitted")),
                reason=str(data.get("reason") or "")[:300],
                tags=[str(tag) for tag in (data.get("tags") or [])][:8],
            )
        except (json.JSONDecodeError, TypeError, ValueError):
            pass
    return Admission(
        session_id=session_id,
        admitted=False,
        reason="judge reply not parseable (fail closed)",
    )


class ModelIntakeJudge:
    """One model call at the gate: admit/reject with a reason.

    `shared` marks a judge riding the runtime's own model; a separately
    configured judge (`APRIL_JUDGE_*`) is never hot-swapped by
    `Runtime.configure_model`.
    """

    def __init__(self, model: Model, model_name: str, *, shared: bool = True):
        self.model = model
        self.model_name = model_name
        self.shared = bool(shared)

    def judge(
        self, evidence: str, *, session_id: str = "", kind: str = "session"
    ) -> Admission:
        refused = pre_gate(evidence)
        if refused is not None:
            refused.session_id = session_id
            return refused
        mission = _MISSIONS.get(kind, _MISSION)
        reply: ChatReply = self.model.complete(
            ChatRequest(
                model=self.model_name,
                temperature=0.2,
                messages=[
                    {"role": "system", "content": mission},
                    {"role": "user", "content": str(evidence)[:EVIDENCE_MAX]},
                ],
            )
        )
        return _parse(reply.text, session_id)


class DryIntakeJudge:
    """Offline structural stand-in: pre-gates only, then a structural admission."""

    def judge(
        self, evidence: str, *, session_id: str = "", kind: str = "session"
    ) -> Admission:
        refused = pre_gate(evidence)
        if refused is not None:
            refused.session_id = session_id
            return refused
        return Admission(session_id=session_id, admitted=True, reason="dry admission")


def session_evidence(memory, session_id: str, *, limit: int = 1000) -> str:
    """Package one session's transcript as learning evidence text."""
    lines = []
    for row in memory.history(session_id, limit=limit):
        role = str(row.get("role", "user"))
        content = str(row.get("content", ""))
        lines.append(f"{role}: {content}")
    return "\n".join(lines)[:EVIDENCE_MAX]
