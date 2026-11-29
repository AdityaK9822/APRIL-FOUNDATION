"""Thin FastAPI front door over the Runtime.

Core routes: health, events (SSE + replay), chat (SSE), sessions, skills,
tools, MCP registry CRUD, the limb (body) registry, and learning patterns. The
old ADE/harness/browser routes are retired with an explicit 410: the persona is
now ``april/persona`` and the harness engine is ``april/learning``.
"""

import asyncio
import json
import time
from typing import Any, Optional
from uuid import uuid4

from .serialize import event_to_dict, session_payload, session_summary


def create_app(runtime=None, *, registry=None, patterns=None, env_file=None):
    from fastapi import FastAPI, HTTPException, Query, Request
    from fastapi.responses import StreamingResponse
    from pydantic import BaseModel

    from ..memory.patterns import PatternStore
    from ..body.limbs import (
        DuplicateLimb,
        LimbError,
        LimbRegistry,
        UnknownLimb,
        serial_ports,
    )
    from ..tools.mcp.registry import (
        DuplicateName,
        McpRegistry,
        RegistryError,
        UnknownServer,
    )

    class ChatIn(BaseModel):
        message: str
        session_id: Optional[str] = None
        think: Optional[Any] = None
    class SessionIn(BaseModel):
        session_id: Optional[str] = None

    class SessionPatch(BaseModel):
        title: Optional[str] = None
        pinned: Optional[bool] = None
        archived: Optional[bool] = None

    class StatusIn(BaseModel):
        status: str

    class McpIn(BaseModel):
        name: str
        transport: str = "stdio"
        command: Optional[str] = None
        args: Optional[list[str]] = None
        url: Optional[str] = None
        env: Optional[dict[str, str]] = None
        enabled: bool = True

    class McpPatch(BaseModel):
        name: Optional[str] = None
        transport: Optional[str] = None
        command: Optional[str] = None
        args: Optional[list[str]] = None
        url: Optional[str] = None
        env: Optional[dict[str, str]] = None
        enabled: Optional[bool] = None

    class LimbIn(BaseModel):
        name: str
        transport: str = "http"
        address: str
        risk: str = "low"

    class LLMIn(BaseModel):
        base_url: str
        model: str
        api_key: Optional[str] = None
        provider: Optional[str] = None

    class IntakeIn(BaseModel):
        session_ids: list[str]

    class DataIn(BaseModel):
        data: str
        title: Optional[str] = None

    class ReflectionIn(BaseModel):
        limit: int = 5

    class LearningIn(BaseModel):
        passive_learning: Optional[bool] = None

    app = FastAPI(title="APRIL")
    app.state.runtime = runtime
    app.state.registry = registry or McpRegistry()
    app.state.patterns = patterns or PatternStore()
    app.state.current_session = "default"
    app.state.settings = None
    app.state.env_file = env_file or ".env"

    def _runtime():
        if app.state.runtime is None:
            from ..app import build

            app.state.runtime = build(_settings())
        return app.state.runtime

    def _settings():
        if app.state.settings is None:
            from ..config import Settings

            app.state.settings = Settings.from_env(str(app.state.env_file))
        return app.state.settings

    def _source(name: str):
        for source in getattr(_runtime().tools, "sources", []):
            if getattr(source, "name", "") == name:
                return source
        return None

    def _mcp_error(exc: RegistryError) -> HTTPException:
        if isinstance(exc, UnknownServer):
            return HTTPException(status_code=404, detail=str(exc))
        if isinstance(exc, DuplicateName):
            return HTTPException(status_code=409, detail=str(exc))
        return HTTPException(status_code=422, detail=str(exc))

    def _refresh_mcp() -> None:
        source = _source("mcp")
        refresh = getattr(source, "refresh", None)
        if callable(refresh):
            try:
                refresh()
            except Exception:
                pass

    def _limbs():
        devices = getattr(_runtime(), "devices", None)
        sources = getattr(devices, "sources", [])
        return next((source for source in sources if isinstance(source, LimbRegistry)), None)

    def _title_if_needed(runtime, session_id: str, message: str) -> None:
        """Name a session from its first user turn, once."""
        info = runtime.memory.session(session_id)
        if info is None or info.metadata.get("title"):
            return
        title = " ".join(message.split())[:48].strip()
        if title:
            runtime.memory.update_session_metadata(session_id, {"title": title})

    @app.get("/healthz")
    def healthz() -> dict:
        return {
            "status": "ok",
            "agent": app.state.runtime is not None,
            "session_id": app.state.current_session,
        }

    @app.get("/api/events")
    async def events(request: Request):
        bus = _runtime().events
        queue: asyncio.Queue = asyncio.Queue()
        loop = asyncio.get_running_loop()

        def forward(event):
            loop.call_soon_threadsafe(queue.put_nowait, event_to_dict(event))

        sub_id = bus.subscribe("*", forward)

        async def stream():
            yield 'event: connected\ndata: {"status": "connected"}\n\n'
            try:
                while True:
                    if await request.is_disconnected():
                        break
                    try:
                        item = await asyncio.wait_for(queue.get(), timeout=15.0)
                    except asyncio.TimeoutError:
                        yield ": keepalive\n\n"
                        continue
                    yield f"event: {item['type']}\ndata: {json.dumps(item)}\n\n"
            finally:
                bus.unsubscribe(sub_id)

        return StreamingResponse(stream(), media_type="text/event-stream")

    @app.get("/api/events/history")
    def event_history(
        limit: int = 200, exclude: list[str] = Query(default=[])
    ) -> dict:
        if not 0 <= limit <= 1000:
            raise HTTPException(status_code=422, detail="limit must be within 0..1000")
        skipped = set(exclude)
        rows = [
            event_to_dict(event)
            for event in _runtime().events.get_history(limit=1000)
            if event.event_type not in skipped
        ]
        rows = rows[-limit:] if limit else []
        return {
            "events": rows,
            "count": len(rows),
            "types": sorted({row["type"] for row in rows}),
        }

    @app.post("/api/chat")
    async def chat(body: ChatIn):
        runtime = _runtime()
        session_id = body.session_id or app.state.current_session

        async def stream():
            yield 'event: chat.started\ndata: {"status": "started"}\n\n'
            try:
                reply = await asyncio.to_thread(
                    runtime.respond, body.message, session_id, think=body.think
                )
                _title_if_needed(runtime, session_id, body.message)
                yield (
                    "event: message.delta\ndata: "
                    + json.dumps({"content": reply})
                    + "\n\n"
                )
                yield 'event: chat.done\ndata: {"status": "done"}\n\n'
            except Exception as exc:
                yield "event: error\ndata: " + json.dumps({"message": str(exc)}) + "\n\n"

        return StreamingResponse(stream(), media_type="text/event-stream")

    @app.post("/api/sessions/clear")
    def clear() -> dict:
        app.state.current_session = f"session-{uuid4().hex[:8]}"
        return {"status": "cleared", "session_id": app.state.current_session}

    @app.get("/api/context")
    def context() -> dict:
        runtime = _runtime()
        session_id = app.state.current_session
        history = runtime.memory.history(session_id, limit=1000)
        info = runtime.memory.session(session_id)
        return {
            "available": True,
            "session_id": session_id,
            "message_count": len(history),
            "created_at": info.created_at if info else "",
            "tools_available": [schema.name for schema in runtime.tools.schemas()],
            **runtime.usage,
        }

    @app.get("/api/tokens")
    def tokens() -> dict:
        return {"session_id": app.state.current_session, **_runtime().usage}

    @app.get("/api/session/current")
    def session_current(session_id: Optional[str] = None) -> dict:
        runtime = _runtime()
        target = session_id or app.state.current_session
        info = runtime.memory.session(target)
        return session_payload(
            target,
            runtime.memory.history(target, limit=200),
            info.metadata if info else None,
        )

    @app.get("/api/sessions")
    def sessions_list(limit: int = 100, include_archived: bool = False) -> dict:
        rows = _runtime().memory.sessions(limit=limit, include_archived=include_archived)
        return {
            "sessions": [session_summary(row) for row in rows],
            "available": True,
        }

    @app.post("/api/sessions/new")
    def sessions_new() -> dict:
        # No row until the first turn: an empty session has nothing to store.
        # `remember()` creates the session row with the first message.
        app.state.current_session = f"session-{uuid4().hex[:8]}"
        return {"session_id": app.state.current_session, "status": "created"}

    @app.get("/api/session/{session_id}")
    def session_get(session_id: str, limit: int = 200, before_id: Optional[int] = None) -> dict:
        runtime = _runtime()
        info = runtime.memory.session(session_id)
        if info is None:
            raise HTTPException(status_code=404, detail="unknown session")
        return session_payload(
            session_id,
            runtime.memory.history(session_id, limit=limit, before_id=before_id),
            info.metadata,
        )

    @app.patch("/api/session/{session_id}")
    def session_patch(session_id: str, body: SessionPatch) -> dict:
        patch = body.model_dump(exclude_none=True)
        if "title" in patch:
            patch["title"] = str(patch["title"]).strip()
            if not patch["title"]:
                raise HTTPException(status_code=422, detail="title cannot be empty")
        metadata = _runtime().memory.update_session_metadata(session_id, patch)
        if metadata is None:
            raise HTTPException(status_code=404, detail="unknown session")
        info = _runtime().memory.session(session_id)
        return session_summary(
            {
                "id": session_id,
                "created_at": info.created_at if info else "",
                "message_count": info.message_count if info else 0,
                "metadata": metadata,
            }
        )

    @app.delete("/api/session/{session_id}")
    def session_delete(session_id: str) -> dict:
        runtime = _runtime()
        if runtime.memory.session(session_id) is None:
            raise HTTPException(status_code=404, detail="unknown session")
        messages, _ = runtime.memory.delete_session(session_id)
        if app.state.current_session == session_id:
            app.state.current_session = f"session-{uuid4().hex[:8]}"
        return {"deleted": True, "deleted_messages": messages, "session_id": session_id}

    @app.post("/api/session/restore")
    def session_restore(body: SessionIn) -> dict:
        if not body.session_id:
            raise HTTPException(status_code=422, detail="session_id is required")
        app.state.current_session = body.session_id
        history = _runtime().memory.history(body.session_id, limit=10000)
        return {
            "session_id": body.session_id,
            "message_count": len(history),
            "status": "restored",
        }

    @app.get("/api/skills")
    def skills() -> dict:
        source = _source("skills")
        loader = getattr(source, "loader", None)
        if loader is None:
            return {"skills": [], "root": ""}
        return {
            "skills": [
                {
                    "name": skill.name,
                    "description": skill.description,
                    "scope": skill.scope,
                    "path": str(skill.path),
                }
                for skill in loader.discover()
            ],
            "root": str(getattr(loader, "workspace", "")),
        }

    @app.get("/api/skills/{name}")
    def skill_detail(name: str) -> dict:
        source = _source("skills")
        loader = getattr(source, "loader", None)
        if loader is None:
            raise HTTPException(status_code=404, detail="skills unavailable")
        skill = loader.load(name)
        if skill is None:
            raise HTTPException(status_code=404, detail=f"unknown skill {name!r}")
        return {
            "name": skill.name,
            "description": skill.description,
            "scope": skill.scope,
            "path": str(skill.path),
            "body": skill.body,
            "text": skill.text,
        }

    @app.get("/api/tools")
    def tools() -> dict:
        runtime = _runtime()
        return {
            "available": True,
            "tools": [
                {"name": schema.name, "description": schema.description}
                for schema in runtime.tools.schemas()
            ],
        }

    @app.get("/api/mcp/status")
    def mcp_status() -> dict:
        source = _source("mcp")
        if source is None:
            return {"available": False, "servers": [], "tools": [], "error": ""}
        return {"available": True, **source.status()}

    @app.get("/api/mcp/servers")
    def mcp_list() -> dict:
        return {"servers": app.state.registry.list()}

    @app.post("/api/mcp/servers", status_code=201)
    def mcp_create(body: McpIn) -> dict:
        try:
            record = app.state.registry.add(
                name=body.name,
                transport=body.transport,
                command=body.command,
                args=body.args,
                url=body.url,
                env=body.env,
                enabled=body.enabled,
            )
        except RegistryError as exc:
            raise _mcp_error(exc)
        _refresh_mcp()
        return record

    @app.patch("/api/mcp/servers/{server_id}")
    def mcp_update(server_id: str, body: McpPatch) -> dict:
        try:
            record = app.state.registry.update(
                server_id, body.model_dump(exclude_none=True)
            )
        except RegistryError as exc:
            raise _mcp_error(exc)
        _refresh_mcp()
        return record

    @app.delete("/api/mcp/servers/{server_id}")
    def mcp_delete(server_id: str) -> dict:
        try:
            app.state.registry.delete(server_id)
        except RegistryError as exc:
            raise _mcp_error(exc)
        _refresh_mcp()
        return {"status": "deleted", "id": server_id}

    @app.post("/api/mcp/servers/{server_id}/test")
    def mcp_test(server_id: str) -> dict:
        try:
            return app.state.registry.test(server_id)
        except RegistryError as exc:
            raise _mcp_error(exc)

    @app.get("/api/body")
    def body_list() -> dict:
        registry = _limbs()
        try:
            records = registry.records() if registry is not None else []
        except LimbError as exc:
            raise HTTPException(status_code=500, detail=str(exc))
        registered = {row.get("id") for row in records}
        devices = getattr(_runtime(), "devices", None)
        rows = [
            {
                "id": device.id,
                "name": device.name,
                "kind": device.kind,
                "risk": device.risk,
                "address": device.address,
                "source": "registry" if device.id in registered else "env",
                "removable": device.id in registered,
            }
            for device in (devices.devices() if devices is not None else [])
        ]
        return {"devices": rows, "registry": registry is not None, "ports": serial_ports()}

    @app.post("/api/body", status_code=201)
    def body_create(body: LimbIn) -> dict:
        registry = _limbs()
        if registry is None:
            raise HTTPException(
                status_code=409, detail="no limb registry is mounted in this runtime"
            )
        devices = getattr(_runtime(), "devices", None)
        taken = {device.id for device in devices.devices()} if devices is not None else set()
        try:
            return registry.add(
                name=body.name,
                transport=body.transport,
                address=body.address,
                risk=body.risk,
                taken=taken,
            )
        except DuplicateLimb as exc:
            raise HTTPException(status_code=409, detail=str(exc))
        except LimbError as exc:
            raise HTTPException(status_code=422, detail=str(exc))

    @app.delete("/api/body/{device_id}")
    def body_delete(device_id: str) -> dict:
        registry = _limbs()
        if registry is None:
            raise HTTPException(
                status_code=409, detail="no limb registry is mounted in this runtime"
            )
        try:
            registry.delete(device_id)
        except UnknownLimb:
            devices = getattr(_runtime(), "devices", None)
            known = (
                {device.id for device in devices.devices()} if devices is not None else set()
            )
            if device_id in known:
                raise HTTPException(
                    status_code=409,
                    detail=(
                        "registered by .env (APRIL_ESP32_DEVICES / APRIL_SERIAL_DEVICES); "
                        "edit .env and restart to remove it"
                    ),
                )
            raise HTTPException(status_code=404, detail=f"unknown limb id: {device_id!r}")
        except LimbError as exc:
            raise HTTPException(status_code=500, detail=str(exc))
        return {"status": "deleted", "id": device_id}

    @app.post("/api/body/{device_id}/test")
    def body_test(device_id: str) -> dict:
        """Probe one limb through the body seam — the same read `body_read` performs."""
        devices = getattr(_runtime(), "devices", None)
        if devices is None or not any(
            device.id == device_id for device in devices.devices()
        ):
            raise HTTPException(status_code=404, detail=f"unknown limb id: {device_id!r}")
        started = time.monotonic()
        telemetry = devices.read(device_id)
        return {
            "id": device_id,
            "ok": telemetry.ok,
            "error": telemetry.error,
            "latency_ms": int((time.monotonic() - started) * 1000),
            "summary": json.dumps(telemetry.data, ensure_ascii=False) if telemetry.data else "",
        }

    @app.get("/api/patterns")
    def patterns_list(
        session_id: Optional[str] = None,
        status: Optional[str] = None,
        limit: int = 100,
    ) -> dict:
        return {
            "patterns": app.state.patterns.patterns(
                session_id=session_id, status=status, limit=limit
            )
        }

    @app.patch("/api/patterns/{pattern_id}/status")
    def patterns_status(pattern_id: int, body: StatusIn) -> dict:
        try:
            app.state.patterns.set_status(pattern_id, body.status)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc))
        return {"id": pattern_id, "status": body.status}

    @app.get("/api/settings/llm")
    def llm_settings() -> dict:
        settings = _settings()
        return {
            "provider": settings.llm,
            "base_url": settings.api_base_url,
            "model": settings.model,
            "key_set": bool(settings.api_key),
        }

    @app.get("/api/models")
    def list_models() -> dict:
        settings = _settings()
        base_url = settings.api_base_url.rstrip("/")
        provider = settings.llm
        api_key = settings.api_key
        models: list[str] = []
        try:
            if provider == "ollama":
                host = base_url[: -len("/v1")] if base_url.endswith("/v1") else base_url
                import urllib.request

                with urllib.request.urlopen(host + "/api/tags", timeout=10) as resp:
                    data = json.loads(resp.read())
                models = [m.get("name") for m in data.get("models", []) if m.get("name")]
            else:
                import urllib.request

                req = urllib.request.Request(base_url + "/models")
                if api_key:
                    req.add_header("Authorization", "Bearer " + api_key)
                with urllib.request.urlopen(req, timeout=10) as resp:
                    data = json.loads(resp.read())
                models = [m.get("id") for m in data.get("data", []) if m.get("id")]
        except Exception:
            models = []
        return {"provider": provider, "models": models}

    @app.get("/api/intelligence")
    def intelligence() -> dict:
        """The thinking levels this exact model offers, from the provider itself."""
        from ..llm import capabilities

        settings = _settings()
        return capabilities.for_model(
            settings.llm, settings.api_base_url, settings.api_key, settings.model
        )

    @app.post("/api/models/pull")
    def pull_model(body: dict) -> dict:
        settings = _settings()
        base_url = settings.api_base_url.rstrip("/")
        name = (body.get("name") or "").strip()
        if not name:
            raise HTTPException(status_code=422, detail="name is required")
        host = base_url[: -len("/v1")] if base_url.endswith("/v1") else base_url
        import urllib.request

        payload = json.dumps({"name": name, "stream": False}).encode()
        req = urllib.request.Request(host + "/api/pull", data=payload, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                data = json.loads(resp.read() or b"{}")
        except Exception as exc:
            raise HTTPException(status_code=502, detail=str(exc))
        return {"name": name, "status": data.get("status", "done")}

    @app.put("/api/settings/llm")
    def llm_update(body: LLMIn) -> dict:
        import os
        from dataclasses import replace

        from ..config import write_env
        from ..llm.ollama import OllamaModel
        from ..llm.openai import OpenAIModel

        base_url = body.base_url.strip().rstrip("/")
        model_name = body.model.strip()
        if not base_url.startswith(("http://", "https://")):
            raise HTTPException(status_code=422, detail="base_url must start with http:// or https://")
        if not model_name:
            raise HTTPException(status_code=422, detail="model is required")

        settings = _settings()
        provider = (body.provider or "").strip().lower()
        if provider not in ("openai", "ollama"):
            provider = "ollama" if ":11434" in base_url else "openai"

        api_key = (body.api_key or "").strip() or settings.api_key
        updates = {
            "OPENAI_API_BASE_URL": base_url,
            "OPENAI_MODEL": model_name,
            "APRIL_LLM": provider,
        }
        if (body.api_key or "").strip():
            updates["OPENAI_API_KEY"] = api_key
        write_env(updates, app.state.env_file)
        os.environ.update(updates)

        updated = replace(
            settings, model=model_name, api_base_url=base_url, api_key=api_key, llm=provider
        )
        model = (
            OllamaModel(base_url) if provider == "ollama" else OpenAIModel(api_key, base_url)
        )
        _runtime().configure_model(model, model_name, updated.pricing_per_1k())
        app.state.settings = updated
        return {
            "provider": provider,
            "base_url": base_url,
            "model": model_name,
            "key_set": bool(api_key),
        }

    @app.post("/api/learning/intake/session")
    def learning_intake_session(body: IntakeIn) -> dict:
        if not body.session_ids:
            raise HTTPException(status_code=422, detail="session_ids is required")
        return {"records": _runtime().intake_sessions(body.session_ids)}

    @app.post("/api/learning/intake/data")
    def learning_intake_data(body: DataIn) -> dict:
        if not body.data.strip():
            raise HTTPException(status_code=422, detail="data is required")
        return _runtime().learn_workflow_from_data(
            body.data, title=body.title or ""
        )

    @app.post("/api/learning/intake/reflection")
    def learning_intake_reflection(body: ReflectionIn) -> dict:
        if not 1 <= body.limit <= 50:
            raise HTTPException(status_code=422, detail="limit must be within 1..50")
        return _runtime().intake_reflections(body.limit)

    @app.get("/api/settings/learning")
    def learning_settings() -> dict:
        runtime = _runtime()
        return _learning_state(runtime)

    @app.put("/api/settings/learning")
    def learning_settings_update(body: LearningIn) -> dict:
        import os

        from ..config import write_env

        runtime = _runtime()
        if body.passive_learning is not None:
            runtime.passive = bool(body.passive_learning)
            value = "true" if runtime.passive else "false"
            write_env({"APRIL_PASSIVE_LEARNING": value}, app.state.env_file)
            os.environ["APRIL_PASSIVE_LEARNING"] = value
        return _learning_state(runtime)

    def _learning_state(runtime) -> dict:
        judge = getattr(runtime, "intake", None)
        return {
            "passive_learning": bool(runtime.passive),
            "learn_targets": list(runtime.learn_targets),
            "judge_model": getattr(judge, "model_name", ""),
        }

    @app.get("/api/experience")
    def experience_retired():
        raise HTTPException(
            status_code=410, detail="retired; the experience patterns moved to /api/patterns"
        )

    @app.get("/api/ade/{path:path}")
    def ade_retired(path: str):
        raise HTTPException(
            status_code=410,
            detail="retired; the ADE dissolved into april/persona and april/learning",
        )

    @app.get("/api/harness/{path:path}")
    def harness_retired(path: str):
        raise HTTPException(
            status_code=410,
            detail="retired; the harness engine is april/learning",
        )

    @app.get("/api/browser/{path:path}")
    def browser_retired(path: str):
        raise HTTPException(status_code=410, detail="retired; not part of the new stack")

    return app
