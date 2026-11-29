from pathlib import Path

import json

from fastapi.testclient import TestClient

from april.api.app import create_app
from april.body import CompositeDevices, FakeDevices, LimbRegistry
from april.events import EventBus
from april.learning import Engine, InMemoryLessonStore, MemoryTarget
from april.learning.intake import DryIntakeJudge
from april.llm import ChatReply, FakeModel
from april.memory import InMemoryMemoryStore, MemoryInput, Turn
from april.memory.patterns import PatternStore
from april.persona import Persona
from april.runtime import Runtime
from april.tools import BuiltinSource, McpRegistry, Toolset
from april.tools.skills import SkillLoader, SkillsSource


def _runtime(tmp_path: Path, sources=None, devices=None) -> Runtime:
    return Runtime(
        FakeModel([ChatReply(text="hello")]),
        "test",
        InMemoryMemoryStore(),
        Persona(
            name="test",
            system_text="You are a test.",
            guardrails="",
            temperature=0.2,
            source="test",
        ),
        Toolset(sources or [BuiltinSource(workspace=tmp_path)]),
        EventBus(),
        devices or FakeDevices(),
    )


def _client(tmp_path: Path) -> TestClient:
    app = create_app(
        _runtime(tmp_path),
        registry=McpRegistry(tmp_path / "mcp.json"),
        patterns=PatternStore(tmp_path / "patterns.db"),
    )
    return TestClient(app)


def test_health_and_chat(tmp_path):
    client = _client(tmp_path)
    assert client.get("/healthz").json()["status"] == "ok"
    response = client.post("/api/chat", json={"message": "hi"})
    assert "chat.done" in response.text
    assert "hello" in response.text
    history = client.get("/api/events/history").json()
    assert history["count"] >= 1
    current = client.get("/api/session/current").json()
    assert current["session_id"] == "default"
    assert len(current["messages"]) == 2


def test_sessions_and_retired_routes(tmp_path):
    client = _client(tmp_path)
    created = client.post("/api/sessions/new").json()
    assert created["session_id"].startswith("session-")
    current = client.get("/api/session/current").json()
    assert current["session_id"] == created["session_id"]
    # A new session is only an id until the first turn is stored.
    assert client.get("/api/sessions").json()["sessions"] == []
    assert client.get("/api/sessions").json()["available"] is True
    assert isinstance(client.get("/api/skills").json()["skills"], list)
    assert isinstance(client.get("/api/tools").json()["tools"], list)
    assert isinstance(client.get("/api/mcp/servers").json()["servers"], list)
    assert client.get("/api/experience").status_code == 410
    assert client.get("/api/ade/anything").status_code == 410
    assert client.get("/api/harness/anything").status_code == 410
    assert client.get("/api/patterns").status_code == 200


def test_session_lifecycle(tmp_path):
    """Create → chat → load exactly → rename/pin/archive → delete."""
    client = _client(tmp_path)
    session_id = client.post("/api/sessions/new").json()["session_id"]
    client.post("/api/chat", json={"message": "  first   question ", "session_id": session_id})

    listed = client.get("/api/sessions").json()["sessions"]
    assert [row["id"] for row in listed] == [session_id]
    assert listed[0]["title"] == "first question"
    assert listed[0]["message_count"] == 2
    assert listed[0]["pinned"] is False and listed[0]["archived"] is False

    detail = client.get(f"/api/session/{session_id}").json()
    assert [message["role"] for message in detail["messages"]] == ["user", "assistant"]
    assert detail["messages"][0]["created_at"]
    assert detail["title"] == "first question"

    renamed = client.patch(f"/api/session/{session_id}", json={"title": "Renamed"})
    assert renamed.json()["title"] == "Renamed"
    assert client.patch(f"/api/session/{session_id}", json={"title": "  "}).status_code == 422
    assert client.patch(f"/api/session/{session_id}", json={"pinned": True}).json()["pinned"] is True

    client.patch(f"/api/session/{session_id}", json={"archived": True})
    assert client.get("/api/sessions").json()["sessions"] == []
    archived = client.get("/api/sessions?include_archived=true").json()["sessions"]
    assert archived[0]["id"] == session_id and archived[0]["archived"] is True

    deleted = client.delete(f"/api/session/{session_id}").json()
    assert deleted == {"deleted": True, "deleted_messages": 2, "session_id": session_id}
    assert client.get(f"/api/session/{session_id}").status_code == 404
    assert client.patch(f"/api/session/{session_id}", json={"pinned": True}).status_code == 404
    assert client.delete(f"/api/session/{session_id}").status_code == 404
    assert client.get("/api/sessions?include_archived=true").json()["sessions"] == []


def test_session_current_accepts_explicit_id(tmp_path):
    """A client owns which session is open; the server has no opinion."""
    client = _client(tmp_path)
    first = client.post("/api/sessions/new").json()["session_id"]
    second = client.post("/api/sessions/new").json()["session_id"]
    client.post("/api/chat", json={"message": "in first", "session_id": first})
    client.post("/api/chat", json={"message": "in second", "session_id": second})
    payload = client.get(f"/api/session/current?session_id={first}").json()
    assert payload["session_id"] == first
    assert [message["content"] for message in payload["messages"]][0] == "in first"


def test_mcp_crud(tmp_path):
    client = _client(tmp_path)
    created = client.post(
        "/api/mcp/servers",
        json={"name": "Local", "transport": "stdio", "command": "echo"},
    )
    assert created.status_code == 201
    assert created.json()["id"] == "local"
    assert client.get("/api/mcp/servers").json()["servers"][0]["name"] == "Local"
    assert client.delete("/api/mcp/servers/local").status_code == 200


def test_llm_settings_roundtrip(tmp_path, monkeypatch):
    env = tmp_path / ".env"
    env.write_text(
        'OPENAI_API_BASE_URL="http://old/v1"\nOPENAI_MODEL="old"\n# keep me\n',
        encoding="utf-8",
    )
    for key in ("OPENAI_API_BASE_URL", "OPENAI_MODEL", "OPENAI_API_KEY", "APRIL_LLM"):
        monkeypatch.delenv(key, raising=False)

    runtime = _runtime(tmp_path)
    app = create_app(
        runtime,
        registry=McpRegistry(tmp_path / "mcp.json"),
        patterns=PatternStore(tmp_path / "patterns.db"),
        env_file=env,
    )
    client = TestClient(app)

    assert client.get("/api/settings/llm").json() == {
        "provider": "openai",
        "base_url": "http://old/v1",
        "model": "old",
        "key_set": False,
    }

    response = client.put(
        "/api/settings/llm",
        json={
            "base_url": "https://openrouter.ai/api/v1/",
            "model": "nvidia/nemotron-3-ultra-550b-a55b:free",
            "api_key": "sk-test",
            "provider": "openai",
        },
    )
    assert response.status_code == 200
    saved = response.json()
    assert saved["base_url"] == "https://openrouter.ai/api/v1"
    assert saved["model"] == "nvidia/nemotron-3-ultra-550b-a55b:free"
    assert saved["key_set"] is True
    assert "api_key" not in saved

    text = env.read_text(encoding="utf-8")
    assert "# keep me" in text
    assert 'OPENAI_API_KEY="sk-test"' in text
    assert 'APRIL_LLM="openai"' in text
    assert runtime.model_name == "nvidia/nemotron-3-ultra-550b-a55b:free"

    after = client.get("/api/settings/llm").json()
    assert after["key_set"] is True
    assert "api_key" not in after

    assert (
        client.put("/api/settings/llm", json={"base_url": "ftp://x", "model": "m"}).status_code
        == 422
    )


def test_intelligence_falls_back_offline(tmp_path, monkeypatch):
    """A bare endpoint keeps the pre-adaptive levels instead of an empty picker."""
    from april.llm import capabilities

    env = tmp_path / ".env"
    env.write_text(
        'OPENAI_API_BASE_URL="http://127.0.0.1:9/v1"\nOPENAI_MODEL="some/model"\n',
        encoding="utf-8",
    )
    for key in ("OPENAI_API_BASE_URL", "OPENAI_MODEL", "OPENAI_API_KEY", "APRIL_LLM"):
        monkeypatch.delenv(key, raising=False)
    monkeypatch.setattr(capabilities, "_catalog", {})  # no models.dev fetch

    client = TestClient(create_app(_runtime(tmp_path), env_file=env))
    body = client.get("/api/intelligence").json()
    assert body["model"] == "some/model"
    assert body["modes"] == ["default", "low", "medium", "high"]


def test_learning_intake_and_settings(tmp_path):
    """Channel 1: select-to-learn route + the passive-learning toggle."""
    env = tmp_path / ".env"
    env.write_text("# keep me\n", encoding="utf-8")
    runtime = _runtime(tmp_path)
    client = TestClient(
        create_app(
            runtime,
            registry=McpRegistry(tmp_path / "mcp.json"),
            patterns=PatternStore(tmp_path / "patterns.db"),
            env_file=env,
        )
    )

    # No judge wired: the gate fails closed, with the reason on the record.
    record = client.post(
        "/api/learning/intake/session", json={"session_ids": ["default"]}
    ).json()["records"][0]
    assert record["admitted"] is False
    assert "no intake judge" in record["reason"]
    assert (
        client.post("/api/learning/intake/session", json={"session_ids": []}).status_code
        == 422
    )

    settings = client.get("/api/settings/learning").json()
    assert settings == {
        "passive_learning": False,
        "learn_targets": [],
        "judge_model": "",
    }

    updated = client.put(
        "/api/settings/learning", json={"passive_learning": True}
    ).json()
    assert updated["passive_learning"] is True
    assert runtime.passive is True
    text = env.read_text(encoding="utf-8")
    assert "# keep me" in text
    assert 'APRIL_PASSIVE_LEARNING="true"' in text


def test_learning_intake_admits_and_learns(tmp_path):
    """A wired dry judge: admitted sessions run the learn targets."""
    store = InMemoryMemoryStore()
    store.remember(Turn(session_id="s1", role="user", content="poll the devices"))
    store.remember(
        Turn(session_id="s1", role="assistant", content="body_read returned two nodes")
    )
    runtime = Runtime(
        FakeModel([ChatReply(text="ok")]),
        "test",
        store,
        Persona(
            name="test",
            system_text="You are a test.",
            guardrails="",
            temperature=0.2,
            source="test",
        ),
        Toolset([BuiltinSource(workspace=tmp_path)]),
        EventBus(),
        FakeDevices(),
        {
            "memory": Engine(
                MemoryTarget(store),
                FakeModel([ChatReply(text='{"entries": ["learned fact"]}')]),
                "test",
                library=InMemoryLessonStore(),
                k=1,
            )
        },
        learn_targets=("memory",),
        intake=DryIntakeJudge(),
    )
    client = TestClient(
        create_app(
            runtime,
            registry=McpRegistry(tmp_path / "mcp.json"),
            patterns=PatternStore(tmp_path / "patterns.db"),
        )
    )

    records = client.post(
        "/api/learning/intake/session", json={"session_ids": ["s1", "gone"]}
    ).json()["records"]
    assert records[0]["admitted"] is True
    assert records[0]["lessons"] == ["memory"]
    assert "learned fact" in store.recall("learned")[0].content["text"]
    assert records[1]["admitted"] is False
    assert records[1]["reason"] == "empty evidence"


def test_learning_intake_data_authors_workflow(tmp_path):
    """Channel 2: data → authored workflow → engine pass → lesson."""
    model = FakeModel(
        [
            ChatReply(text="# Workflow\n\n1. Parse the export.\n2. Reconcile."),
            ChatReply(
                text='{"workflow": "# Workflow\\n\\n1. Parse.\\n2. Reconcile including negatives."}'
            ),
        ]
    )
    runtime = Runtime(
        model,
        "test",
        InMemoryMemoryStore(),
        Persona(
            name="test",
            system_text="You are a test.",
            guardrails="",
            temperature=0.2,
            source="test",
        ),
        Toolset([BuiltinSource(workspace=tmp_path)]),
        EventBus(),
        FakeDevices(),
        learn_targets=(),
        intake=DryIntakeJudge(),
        lessons=InMemoryLessonStore(),
        workflows_root=tmp_path / "workflows",
    )
    client = TestClient(
        create_app(
            runtime,
            registry=McpRegistry(tmp_path / "mcp.json"),
            patterns=PatternStore(tmp_path / "patterns.db"),
        )
    )

    assert (
        client.post("/api/learning/intake/data", json={"data": "  "}).status_code == 422
    )

    result = client.post(
        "/api/learning/intake/data",
        json={"data": "date,amount\n2026-01-01,-5\n", "title": "reconcile"},
    ).json()
    assert result["admitted"] is True
    assert "negatives" in result["workflow"]
    assert Path(result["path"]).is_file()
    assert result["lesson"]["cue"]

    # A secret in the data is refused before any model call.
    before = len(model.requests)
    refused = client.post(
        "/api/learning/intake/data",
        json={"data": "api_key = hunter2secret99"},
    ).json()
    assert refused["admitted"] is False
    assert len(model.requests) == before


def test_skill_transcript(tmp_path):
    root = tmp_path / "skills"
    (root / "demo").mkdir(parents=True)
    (root / "demo" / "SKILL.md").write_text(
        "---\nname: demo\ndescription: demo skill\n---\n\n# Demo\n\nbody text\n",
        encoding="utf-8",
    )
    client = TestClient(
        create_app(
            _runtime(tmp_path, [SkillsSource(SkillLoader(user_roots=[root]))]),
            registry=McpRegistry(tmp_path / "mcp.json"),
            patterns=PatternStore(tmp_path / "patterns.db"),
        )
    )
    detail = client.get("/api/skills/demo").json()
    assert detail["body"].startswith("# Demo")
    assert detail["text"].startswith("---")
    assert client.get("/api/skills/nope").status_code == 404


def test_learning_intake_reflection(tmp_path):
    """Channel 3: stored thinking traces → judge → learn targets."""
    memory = InMemoryMemoryStore()
    memory.add_memory(
        MemoryInput(
            memory_type="reflection",
            content={"text": "I listed the tools before calling one."},
            tags=["reflection"],
        )
    )
    runtime = Runtime(
        FakeModel([ChatReply(text="ok")]),
        "test",
        memory,
        Persona(
            name="test",
            system_text="You are a test.",
            guardrails="",
            temperature=0.2,
            source="test",
        ),
        Toolset([BuiltinSource(workspace=tmp_path)]),
        EventBus(),
        FakeDevices(),
        {
            "memory": Engine(
                MemoryTarget(memory),
                FakeModel([ChatReply(text='{"entries": ["learned"]}')]),
                "test",
                library=InMemoryLessonStore(),
                k=1,
            )
        },
        learn_targets=("memory",),
        intake=DryIntakeJudge(),
    )
    client = TestClient(
        create_app(
            runtime,
            registry=McpRegistry(tmp_path / "mcp.json"),
            patterns=PatternStore(tmp_path / "patterns.db"),
        )
    )

    assert (
        client.post(
            "/api/learning/intake/reflection", json={"limit": 0}
        ).status_code
        == 422
    )
    records = client.post(
        "/api/learning/intake/reflection", json={"limit": 5}
    ).json()["records"]
    assert records[0]["admitted"] is True
    assert records[0]["lessons"] == ["memory"]


def test_body_registration(tmp_path):
    """Add in the UI → the agent's own body_read sees it → delete removes it."""
    from http.server import BaseHTTPRequestHandler, HTTPServer
    from threading import Thread

    class LimbHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            payload = json.dumps(
                {"gpio": {"2": "high"}, "uptime_ms": 1, "pins": [{"pin": 2}]}
            ).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def log_message(self, *args):
            pass

    server = HTTPServer(("127.0.0.1", 0), LimbHandler)
    Thread(target=server.serve_forever, daemon=True).start()

    registry = LimbRegistry(tmp_path / "limbs.json")
    body = CompositeDevices([registry])
    runtime = _runtime(tmp_path, devices=body)
    client = TestClient(
        create_app(
            runtime,
            registry=McpRegistry(tmp_path / "mcp.json"),
            patterns=PatternStore(tmp_path / "patterns.db"),
        )
    )
    try:
        listing = client.get("/api/body").json()
        assert listing["devices"] == [] and listing["registry"] is True
        assert isinstance(listing["ports"], list)

        created = client.post(
            "/api/body",
            json={
                "name": "Bench Lamp",
                "transport": "http",
                "address": f"http://127.0.0.1:{server.server_port}/",
            },
        )
        assert created.status_code == 201, created.text
        assert created.json()["id"] == "bench-lamp"

        rows = client.get("/api/body").json()["devices"]
        assert rows == [
            {
                "id": "bench-lamp",
                "name": "Bench Lamp",
                "kind": "esp32",
                "risk": "low",
                "address": f"http://127.0.0.1:{server.server_port}/",
                "source": "registry",
                "removable": True,
            }
        ]

        # The agent's tool reads the same registry: no restart, no second path.
        tools = BuiltinSource(workspace=tmp_path, devices=body)
        assert "bench-lamp" in tools.dispatch("body_read", {}).content

        probe = client.post("/api/body/bench-lamp/test").json()
        assert probe["ok"] is True and '"high"' in probe["summary"]
        assert probe["latency_ms"] >= 0

        # Refusals never reach disk.
        assert (
            client.post(
                "/api/body",
                json={
                    "name": "Bench Lamp",
                    "transport": "http",
                    "address": "http://x/",
                },
            ).status_code
            == 409
        )
        assert (
            client.post(
                "/api/body",
                json={"name": "Bad", "transport": "serial", "address": "usb0"},
            ).status_code
            == 422
        )
        assert [row["id"] for row in client.get("/api/body").json()["devices"]] == [
            "bench-lamp"
        ]

        assert client.delete("/api/body/bench-lamp").json()["status"] == "deleted"
        assert client.get("/api/body").json()["devices"] == []
        assert "bench-lamp" not in tools.dispatch("body_read", {}).content
        assert client.delete("/api/body/bench-lamp").status_code == 404
        assert client.post("/api/body/missing/test").status_code == 404
    finally:
        server.shutdown()
        server.server_close()

    # A runtime whose body is not registry-backed refuses writes honestly.
    plain = TestClient(
        create_app(
            _runtime(tmp_path),
            registry=McpRegistry(tmp_path / "mcp2.json"),
            patterns=PatternStore(tmp_path / "p2.db"),
        )
    )
    assert plain.get("/api/body").json()["registry"] is False
    assert (
        plain.post(
            "/api/body",
            json={"name": "x", "transport": "http", "address": "http://x/"},
        ).status_code
        == 409
    )
    assert plain.delete("/api/body/fake").status_code == 409
    probe = plain.post("/api/body/fake/test").json()
    assert probe["ok"] is True and "temperature" in probe["summary"]


def test_body_serial_registration(tmp_path):
    """Serial is a first-class registration: pty → registry → probe → write."""
    import os
    import pty
    import select
    from threading import Event, Thread

    master, slave = pty.openpty()
    stop = Event()

    def device():
        buffer = b""
        while not stop.is_set():
            ready, _, _ = select.select([master], [], [], 0.05)
            if not ready:
                continue
            chunk = os.read(master, 1024)
            if not chunk:
                continue
            buffer += chunk
            while b"\n" in buffer:
                line, buffer = buffer.split(b"\n", 1)
                try:
                    command = json.loads(line)
                except json.JSONDecodeError:
                    continue
                reply = json.dumps(
                    {"gpio": {"2": "high", "34": "low"}, "echo": command}
                ).encode()
                os.write(master, reply + b"\n")

    reader = Thread(target=device, daemon=True)
    reader.start()

    registry = LimbRegistry(tmp_path / "limbs.json")
    body = CompositeDevices([registry])
    client = TestClient(
        create_app(
            _runtime(tmp_path, devices=body),
            registry=McpRegistry(tmp_path / "mcp.json"),
            patterns=PatternStore(tmp_path / "patterns.db"),
        )
    )
    try:
        created = client.post(
            "/api/body",
            json={
                "name": "Bench USB",
                "transport": "serial",
                "address": os.ttyname(slave),
            },
        )
        assert created.status_code == 201, created.text
        row = client.get("/api/body").json()["devices"][0]
        assert row["kind"] == "serial" and row["source"] == "registry"

        probe = client.post("/api/body/bench-usb/test").json()
        assert probe["ok"] is True and '"high"' in probe["summary"]

        # The same seam the agent uses; serial answers in wifi mode too.
        wrote = body.write("bench-usb", {"pin": 2, "state": "low"})
        assert wrote.ok and wrote.data["echo"] == {"pin": 2, "state": "low"}
        assert client.delete("/api/body/bench-usb").json()["status"] == "deleted"
    finally:
        stop.set()
        reader.join(timeout=1.0)
        os.close(master)
        os.close(slave)
