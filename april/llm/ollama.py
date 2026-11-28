"""Native Ollama adapter for the Model seam.

Ollama's OpenAI-compatible ``/v1`` route ignores the ``think`` flag; the native
``/api/chat`` route honours it, which is how the UI turns reasoning off.

Stdlib only, so the adapter costs no dependency.
"""

from __future__ import annotations

import asyncio
import json
from typing import AsyncIterator
from urllib.request import Request, urlopen

from .base import ChatReply, ChatRequest, Delta, ToolCall


class OllamaModel:
    def __init__(self, base_url: str = "http://localhost:11434", *, timeout=None):
        host = (base_url or "http://localhost:11434").rstrip("/")
        self.host = host[: -len("/v1")] if host.endswith("/v1") else host
        self.timeout = timeout

    def _messages(self, messages: list[dict]) -> list[dict]:
        """Rewrites OpenAI-style tool messages into Ollama's native shape.

        Native ``arguments`` are an object, calls carry no ``id``/``type``, and a
        tool result names its tool instead of referencing a call id.
        """
        out: list[dict] = []
        names: dict[str, str] = {}
        for message in messages:
            role = message.get("role")
            calls = message.get("tool_calls")
            if role == "assistant" and calls:
                native = []
                for call in calls:
                    fn = call.get("function") or {}
                    try:
                        args = json.loads(fn.get("arguments") or "{}")
                    except (TypeError, ValueError):
                        args = {}
                    names[call.get("id", "")] = fn.get("name", "")
                    native.append(
                        {"function": {"name": fn.get("name", ""), "arguments": args}}
                    )
                out.append(
                    {
                        "role": "assistant",
                        "content": message.get("content") or "",
                        "tool_calls": native,
                    }
                )
            elif role == "tool":
                row = {
                    "role": "tool",
                    "content": message.get("content") or "",
                }
                name = names.get(message.get("tool_call_id", ""))
                if name:
                    row["tool_name"] = name
                out.append(row)
            else:
                out.append(message)
        return out

    def _payload(self, req: ChatRequest, stream: bool) -> dict:
        payload = {
            "model": req.model,
            "messages": self._messages(req.messages),
            "stream": stream,
            "options": {"temperature": req.temperature},
        }
        # ``None`` keeps the provider default; a bool or level string is passed
        # through verbatim (Ollama accepts true/false or "low"/"medium"/"high").
        if req.think is not None:
            payload["think"] = req.think
        if req.tools:
            payload["tools"] = req.tools
        if req.response_format:
            fmt = req.response_format
            schema = fmt.get("json_schema") if isinstance(fmt, dict) else None
            payload["format"] = (schema or {}).get("schema", "json")
        return payload

    def _reply(self, data: dict) -> ChatReply:
        message = data.get("message") or {}
        prompt = int(data.get("prompt_eval_count") or 0)
        completion = int(data.get("eval_count") or 0)
        return ChatReply(
            text=message.get("content") or "",
            reasoning=str(message.get("thinking") or ""),
            tool_calls=[
                ToolCall(
                    id=call.get("id") or f"call_{index}",
                    name=(call.get("function") or {}).get("name", ""),
                    arguments=json.dumps(
                        (call.get("function") or {}).get("arguments") or {}
                    ),
                )
                for index, call in enumerate(message.get("tool_calls") or [])
            ],
            usage={
                "prompt_tokens": prompt,
                "completion_tokens": completion,
                "total_tokens": prompt + completion,
            },
            finish_reason=data.get("done_reason")
            or ("stop" if data.get("done", True) else None),
        )

    def complete(self, req: ChatRequest) -> ChatReply:
        request = Request(
            f"{self.host}/api/chat",
            data=json.dumps(self._payload(req, False)).encode("utf-8"),
            headers={"Content-Type": "application/json"},
        )
        with urlopen(request, timeout=self.timeout) as response:
            return self._reply(json.load(response))

    async def stream(self, req: ChatRequest) -> AsyncIterator[Delta]:
        """One delta carrying the whole answer.

        shortcut: the runtime's only consumer of ``stream`` is the offline
        self-check; the native route has no stdlib async reader. Upgrade to a
        line-by-line reader if a front door starts streaming Ollama directly.
        """
        reply = await asyncio.to_thread(self.complete, req)
        if reply.text or reply.reasoning:
            yield Delta(text=reply.text or None, reasoning=reply.reasoning or None)
        yield Delta(usage=reply.usage, finish_reason=reply.finish_reason or "stop")
