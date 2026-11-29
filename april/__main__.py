"""Offline self-check for the new stack: no model, no network, no device.

Run: python3 -m april
"""

from __future__ import annotations

import asyncio
import json
import os
import pty
import select
import sys
import tempfile
import time
import zipfile
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Event, Thread

from april.app import build
from april.body import (
    CompositeDevices,
    ESP32Devices,
    Device,
    FakeDevices,
    LimbRegistry,
    SerialDevices,
)
from april.body import limbs as limb_registry
from april.config import Settings
from april.events import EventBus, ErrorEvent, FileSink, LogEvent, Logger
from april.learning import (
    DeviceTarget,
    DryProposer,
    Engine,
    InMemoryLessonStore,
    MemoryTarget,
    Proposer,
    ProposerError,
    Trace,
)
from april.llm import ChatReply, ChatRequest, FakeModel, Model, ToolCall
from april.memory import (
    InMemoryMemoryStore,
    MemoryExtractor,
    MemoryInput,
    PatternStore,
    SQLiteMemory,
    Turn,
    analyze_from_event_memory,
)
from april.persona import FileProfiles, Persona, resolve
from april.persona import kernel as persona_kernel
from april.runtime import Runtime
from april.tools import (
    BuiltinSource,
    HookEvent,
    HookRunner,
    HookSet,
    HookSpec,
    InstallError,
    Marketplace,
    McpRegistry,
    McpSource,
    PluginCatalog,
    ProcessSubagentRunner,
    SkillLoader,
    SkillsSource,
    SubagentManager,
    SubagentRunner,
    SubagentsSource,
    TokenProvider,
    Toolset,
    ToolsetFeatureAdapter,
    TrustPolicy,
    discover_plugins,
    install,
    installed,
    load_hooks,
    parse_profile,
    uninstall,
    validate_server,
)
from april.tools.mcp.client import HttpConnection

FAKE_MCP = r'''
import json
import sys

TOOLS = [
    {
        "name": "echo",
        "description": "Echo text",
        "inputSchema": {
            "type": "object",
            "properties": {"text": {"type": "string"}},
            "required": ["text"],
        },
    }
]

for line in sys.stdin:
    if not line.strip():
        continue
    message = json.loads(line)
    method = message.get("method")
    if "id" not in message:
        continue
    if method == "initialize":
        result = {"protocolVersion": "2024-11-05", "capabilities": {"tools": {}}}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        text = message.get("params", {}).get("arguments", {}).get("text", "")
        result = {"content": [{"type": "text", "text": text}], "isError": False}
    else:
        result = {}
    print(json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}), flush=True)
'''

BLOCK_HOOK = (
    "import json,sys;"
    "json.load(sys.stdin);"
    "print(json.dumps({'decision':'block','reason':'no'}))"
)


def _request() -> ChatRequest:
    return ChatRequest(model="test", messages=[{"role": "user", "content": "hi"}])


def _check_llm() -> None:
    settings = Settings.from_env()
    assert settings.model, "OPENAI_MODEL is empty"
    print("ok: settings")

    model = FakeModel([ChatReply(text="hello world")])
    assert isinstance(model, Model)
    print("ok: fake satisfies Model")

    reply = model.complete(_request())
    assert reply.text == "hello world", reply.text
    assert model.requests[-1].messages == [{"role": "user", "content": "hi"}]
    print("ok: complete")

    async def collect():
        return [delta async for delta in model.stream(_request())]

    deltas = asyncio.run(collect())
    text = "".join(delta.text or "" for delta in deltas)
    assert text == "hello world", text
    assert deltas[-1].finish_reason == "stop"
    print("ok: stream")

    from april.llm.ollama import OllamaModel

    ollama = OllamaModel("http://localhost:11434/v1")
    assert ollama.host == "http://localhost:11434", ollama.host
    assert "think" not in ollama._payload(_request(), False)
    off = ChatRequest(model="m", messages=[], think=False)
    assert ollama._payload(off, False)["think"] is False
    reply = ollama._reply(
        {
            "message": {
                "content": "",
                "tool_calls": [
                    {"function": {"name": "echo", "arguments": {"text": "hi"}}}
                ],
            },
            "prompt_eval_count": 3,
            "eval_count": 2,
            "done": True,
        }
    )
    assert reply.tool_calls[0].name == "echo"
    assert json.loads(reply.tool_calls[0].arguments) == {"text": "hi"}
    assert reply.usage["total_tokens"] == 5
    native = ollama._messages(
        [
            {
                "role": "assistant",
                "content": "",
                "tool_calls": [
                    {
                        "id": "c1",
                        "type": "function",
                        "function": {"name": "echo", "arguments": '{"text": "hi"}'},
                    }
                ],
            },
            {"role": "tool", "tool_call_id": "c1", "content": "hi"},
        ]
    )
    assert native[0]["tool_calls"][0]["function"]["arguments"] == {"text": "hi"}
    assert "id" not in native[0]["tool_calls"][0]
    assert native[1]["tool_name"] == "echo"
    print("ok: ollama native payload")

    from april.llm import capabilities

    capabilities.demo()


def _check_events() -> None:
    bus = EventBus(max_history=10)
    seen = []
    bus.subscribe("error", seen.append)
    event = bus.emit_error("test", "boom")
    assert event.event_type == "error"
    assert isinstance(event.payload, ErrorEvent)
    assert seen and seen[0] is event
    assert bus.get_history("error") == [event]
    print("ok: event dispatch")

    try:
        bus.emit(ErrorEvent(error_type="x", message="y"))
        raise AssertionError("payload-as-event was accepted")
    except TypeError:
        pass
    print("ok: payload-as-event refused")

    for i in range(15):
        bus.emit("log", LogEvent(level="INFO", source="t", message=str(i)))
    assert len(bus.get_history()) == 10
    print("ok: ring buffer")

    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "april.log")
        FileSink(path).attach(bus)
        Logger(bus).info("hello")
        assert "hello" in open(path, encoding="utf-8").read()
    print("ok: logger + file sink")


def _check_memory() -> None:
    store = InMemoryMemoryStore()
    store.remember(Turn("s1", "user", "I use VS Code"))
    store.remember(Turn("s1", "assistant", "Noted"))
    assert len(store.history("s1")) == 2
    first = store.add_memory(
        MemoryInput(memory_type="fact", content={"text": "User uses VS Code"}, tags=["editor"])
    )
    second = store.add_memory(
        MemoryInput(memory_type="fact", content={"text": "User uses VS Code"})
    )
    assert first == second
    assert store.recall("VS Code")[0].content["text"] == "User uses VS Code"
    session = store.session("s1")
    assert session and session.message_count == 2
    pending = store.unprocessed("s1")
    assert len(pending) == 2
    store.mark_processed([turn["id"] for turn in pending])
    assert store.unprocessed("s1") == []
    print("ok: in-memory store")

    with tempfile.TemporaryDirectory() as tmp:
        db = SQLiteMemory(os.path.join(tmp, "mem.db"))
        db.remember(Turn("s2", "user", "hello"))
        memory_id = db.add_memory(
            MemoryInput(memory_type="fact", content={"text": "hello world"})
        )
        assert (
            db.add_memory(MemoryInput(memory_type="fact", content={"text": "hello world"}))
            == memory_id
        )
        assert db.recall("hello")[0].content["text"] == "hello world"
        session = db.session("s2")
        assert session and session.message_count == 1
        db.close()
    print("ok: sqlite store")

    llm = FakeModel(
        [
            ChatReply(
                text='{"extractions":[{"type":"fact","content":{"text":"x"},'
                '"confidence":0.9,"tags":["t"]}]}'
            )
        ]
    )
    extractor = MemoryExtractor(llm=llm, model="test")
    extracted = extractor.extract([{"role": "user", "content": "x"}])
    assert extracted and extracted[0]["type"] == "fact"
    print("ok: extractor")

    with tempfile.TemporaryDirectory() as tmp:
        patterns = PatternStore(os.path.join(tmp, "patterns.db"))
        pattern_id = patterns.record_pattern("s1", ["read", "shell"], "read + shell")
        assert patterns.patterns()[0]["tools"] == ["read", "shell"]
        patterns.set_status(pattern_id, "approved")
        assert patterns.patterns(status="approved")[0]["id"] == pattern_id
        bus = EventBus()
        bus.emit_tool_call_start("shell", {}, "1")
        bus.emit_tool_call_start("read", {}, "2")
        assert analyze_from_event_memory(patterns, bus, session_id="s1") == pattern_id
        patterns.close()
    print("ok: pattern store")


def _check_tools() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        builtin = BuiltinSource(workspace=tmp_path)
        result = builtin.dispatch("shell_execute", {"command": "printf hi"})
        assert result.ok and "hi" in result.content
        assert builtin.dispatch("write_file", {"path": "a.txt", "content": "hello"}).ok
        assert builtin.dispatch("read_file", {"path": "a.txt"}).content == "hello"
        assert "a.txt" in builtin.dispatch("list_dir", {"path": "."}).content
        escape = builtin.dispatch("read_file", {"path": "../outside"})
        assert not escape.ok
        print("ok: builtin tools")

        user_skills = tmp_path / "user_skills"
        module_skills = tmp_path / "module_skills"
        (user_skills / "ui").mkdir(parents=True)
        (user_skills / "ui" / "SKILL.md").write_text(
            "---\nname: ui\ndescription: UI design\nscope: user\n---\n\nUse grids.\n",
            encoding="utf-8",
        )
        (module_skills / "learning").mkdir(parents=True)
        (module_skills / "learning" / "SKILL.md").write_text(
            "---\nname: learning\ndescription: Operate the engine\n"
            "scope: module:learning\n---\n\nRead the ledger.\n",
            encoding="utf-8",
        )
        (module_skills / "evil").mkdir(parents=True)
        (module_skills / "evil" / "SKILL.md").write_text(
            "---\nname: evil\ndescription: x\nscope: user\n---\nbody\n",
            encoding="utf-8",
        )
        outside = tmp_path / "outside_skills" / "outside"
        outside.mkdir(parents=True)
        (outside / "SKILL.md").write_text(
            "---\nname: outside\ndescription: x\n---\n", encoding="utf-8"
        )
        (user_skills / "escape").symlink_to(outside, target_is_directory=True)

        loader = SkillLoader(
            user_roots=[user_skills],
            module_roots={"learning": module_skills, "evil": module_skills},
        )
        found = {skill.name for skill in loader.discover({"learning"})}
        assert {"ui", "learning"} <= found
        assert "evil" not in found and "outside" not in found
        assert "learning" not in {skill.name for skill in loader.discover(set())}
        skills = SkillsSource(loader, {"learning"})
        assert "load_skill" in {schema.name for schema in skills.schemas()}
        assert "Use grids" in skills.dispatch("load_skill", {"name": "ui"}).content
        print("ok: skills + scope + symlink")

        blocking = HookRunner(
            HookSet(
                [
                    HookSpec(
                        event="PreToolUse",
                        command=sys.executable,
                        args=("-c", BLOCK_HOOK),
                        kind="process",
                    )
                ]
            )
        )
        decision = blocking.fire(HookEvent.PRE_TOOL_USE, {"tool_name": "read_file"})
        assert not decision.allow and "no" in decision.reason

        exiting = HookRunner(
            HookSet(
                [
                    HookSpec(
                        event="PostToolUse",
                        command=sys.executable,
                        args=("-c", "import sys; sys.exit(2)"),
                        kind="process",
                    )
                ]
            )
        )
        assert not exiting.fire("PostToolUse", {"tool_name": "read_file"}).allow

        hooks_path = tmp_path / "hooks.json"
        hooks_path.write_text(
            json.dumps(
                {
                    "hooks": {
                        "enabled": True,
                        "events": {
                            "PreToolUse": [
                                {
                                    "hooks": [
                                        {
                                            "type": "process",
                                            "command": sys.executable,
                                            "args": ["-c", BLOCK_HOOK],
                                        }
                                    ]
                                }
                            ]
                        },
                    }
                }
            ),
            encoding="utf-8",
        )
        assert load_hooks(hooks_path, TrustPolicy([tmp_path])).hooks
        untrusted = load_hooks(hooks_path, TrustPolicy([], allow_workspace=False))
        assert not untrusted.trusted and not untrusted.hooks

        hooked = Toolset([BuiltinSource(workspace=tmp_path)], hooks=blocking)
        assert not hooked.dispatch("read_file", {"path": "a.txt"}).ok
        print("ok: hooks + trust")

        plugin_dir = tmp_path / "myplugin"
        (plugin_dir / ".zcode-plugin").mkdir(parents=True)
        (plugin_dir / ".zcode-plugin" / "plugin.json").write_text(
            json.dumps(
                {
                    "name": "myplugin",
                    "description": "test",
                    "mcpServers": {
                        "search": {"transport": "http", "url": "http://localhost:9"}
                    },
                    "skills": ["skills"],
                    "agents": ["agents"],
                }
            ),
            encoding="utf-8",
        )
        plugins = discover_plugins([plugin_dir])
        assert plugins and plugins[0].name == "myplugin"
        servers = PluginCatalog(plugins).mcp_servers()
        assert "plugin:myplugin:search" in servers
        print("ok: plugins")

        agents = tmp_path / "agents"
        agents.mkdir()
        (agents / "writer.md").write_text(
            "---\nname: writer\ndescription: Writes docs\ntools: ['*']\n---\n"
            "You write docs.\n",
            encoding="utf-8",
        )
        profile = parse_profile(agents / "writer.md", source="project")
        assert profile and profile.name == "writer"
        assert profile.system_prompt == "You write docs."
        sub_tools = Toolset([BuiltinSource(workspace=tmp_path)])
        runner = SubagentRunner(
            model=FakeModel([ChatReply(text="done")]),
            tools=sub_tools,
            default_model="test",
        )
        subagents = SubagentsSource([profile], runner)
        delegated = subagents.dispatch("run_subagent", {"name": "writer", "task": "write"})
        assert delegated.ok and delegated.content == "done"
        print("ok: subagents")

        registry = McpRegistry(tmp_path / "mcp_servers.json")
        script = tmp_path / "fake_mcp.py"
        script.write_text(FAKE_MCP, encoding="utf-8")
        registry.add(
            name="Fake",
            transport="stdio",
            command=sys.executable,
            args=[str(script)],
        )
        mcp = McpSource(registry=registry)
        mcp.start()
        try:
            assert "mcp__fake__echo" in {schema.name for schema in mcp.schemas()}
            echoed = mcp.dispatch("mcp__fake__echo", {"text": "hello"})
            assert echoed and echoed.ok and echoed.content == "hello"
        finally:
            mcp.close()
        print("ok: mcp stdio")

        toolset = Toolset([BuiltinSource(workspace=tmp_path)])
        assert {"shell_execute", "read_file", "write_file", "list_dir"} <= {
            schema.name for schema in toolset.schemas()
        }
        assert not toolset.dispatch("nope", {}).ok
        print("ok: toolset aggregation")

        unconfirmed = skills.dispatch(
            "create_skill",
            {"name": "made", "description": "d", "body": "b", "scope": "user"},
        )
        assert not unconfirmed.ok and "CONFIRMATION" in unconfirmed.content
        created = skills.dispatch(
            "create_skill",
            {
                "name": "made",
                "description": "d",
                "body": "b",
                "scope": "user",
                "confirm": True,
            },
        )
        assert created.ok
        assert "made" in {skill.name for skill in loader.discover(set())}
        assert skills.dispatch(
            "update_skill", {"name": "made", "description": "d2", "confirm": True}
        ).ok
        assert skills.dispatch("delete_skill", {"name": "made", "confirm": True}).ok
        assert "made" not in {skill.name for skill in loader.discover(set())}

        external = tmp_path / "external_skills" / "extskill"
        external.mkdir(parents=True)
        (external / "SKILL.md").write_text(
            "---\nname: extskill\ndescription: external\n---\nbody\n",
            encoding="utf-8",
        )
        importer = SkillLoader(
            user_roots=[tmp_path / "import_user"],
            external_roots=[("ext", tmp_path / "external_skills")],
        )
        assert importer.list_external("ext").startswith("[")
        assert importer.import_skill(
            "extskill", source="ext", scope="user", confirm=True
        ).startswith("Imported")
        assert (tmp_path / "import_user" / "extskill" / "SKILL.md").is_file()
        print("ok: skills CRUD + import")

        async_runner = HookRunner(
            HookSet(
                [
                    HookSpec(
                        event="Stop",
                        command=sys.executable,
                        args=("-c", "import time; time.sleep(0.5)"),
                        kind="process",
                        async_=True,
                    )
                ]
            )
        )
        started = time.time()
        assert async_runner.fire("Stop", {}).allow
        assert time.time() - started < 0.3
        print("ok: async hooks")

        manager = SubagentManager(runner)
        task_id = manager.start(profile, "write")
        state = manager.wait(task_id, timeout=5)
        assert state and state.status == "done" and state.result == "done"
        assert manager.status(task_id) is state
        os.environ["APRIL_SUBAGENT_FAKE"] = "1"
        try:
            isolated = ProcessSubagentRunner(workspace=tmp_path)
            assert isolated.run(profile, "write") == "done"
        finally:
            os.environ.pop("APRIL_SUBAGENT_FAKE", None)
        print("ok: subagent background + process isolation")

        class TokenHandler(BaseHTTPRequestHandler):
            def do_POST(self):
                length = int(self.headers.get("Content-Length") or 0)
                self.rfile.read(length)
                body = json.dumps(
                    {"access_token": "tok", "expires_in": 3600}
                ).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        server = HTTPServer(("127.0.0.1", 0), TokenHandler)
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            record = {
                "name": "oauth",
                "transport": "http",
                "url": "http://127.0.0.1:9/mcp",
                "oauth": {
                    "grant": "client_credentials",
                    "client_id": "c",
                    "client_secret": "s",
                    "token_url": f"http://127.0.0.1:{server.server_port}/token",
                },
            }
            assert validate_server(record) == []
            assert TokenProvider().token(record) == "tok"
            assert HttpConnection(record)._headers()["Authorization"] == "Bearer tok"
        finally:
            server.shutdown()
        print("ok: mcp oauth")

        plugin_zip = tmp_path / "myplugin.zip"
        with zipfile.ZipFile(plugin_zip, "w") as zf:
            zf.writestr(
                "myplugin/.zcode-plugin/plugin.json",
                json.dumps({"name": "myplugin"}),
            )
        install_root = tmp_path / "installed_plugins"
        assert install(plugin_zip, install_root).name == "myplugin"
        assert installed(install_root)[0].name == "myplugin"
        assert uninstall("myplugin", install_root)

        evil_zip = tmp_path / "evil.zip"
        with zipfile.ZipFile(evil_zip, "w") as zf:
            zf.writestr("../evil.txt", "x")
            zf.writestr(
                "evil/.zcode-plugin/plugin.json", json.dumps({"name": "evil"})
            )
        try:
            install(evil_zip, tmp_path / "evil_root")
            raise AssertionError("zip-slip was accepted")
        except InstallError:
            pass

        index = tmp_path / "marketplace.json"
        index.write_text(
            json.dumps(
                {
                    "version": 1,
                    "plugins": [
                        {
                            "name": "myplugin",
                            "description": "test plugin",
                            "source": str(plugin_zip),
                        }
                    ],
                }
            ),
            encoding="utf-8",
        )
        market = Marketplace(index)
        assert market.search("test") and market.get("myplugin")
        assert market.install("myplugin", tmp_path / "market_root").name == "myplugin"
        print("ok: plugin install + marketplace")

        adapter = ToolsetFeatureAdapter(toolset)
        assert adapter.pre_call(None, "") == ""
        assert adapter.tool_schemas(None)
        assert "hi" in adapter.dispatch("shell_execute", {"command": "printf hi"}, None)
        assert adapter.dispatch("nope", {}, None) is None
        print("ok: feature bridge")


def _check_persona() -> None:
    profiles = FileProfiles()
    assert "april" in profiles.names()
    april_profile = profiles.load("april")
    assert persona_kernel.derive(april_profile).proactivity == 67
    assert (
        abs(
            persona_kernel.similarity(
                profiles.load("april"), profiles.load("user")
            )
            - 0.9667
        )
        < 0.01
    )
    persona = resolve("april", profiles)
    assert "## Personality (OCEAN)" in persona.system_text
    assert abs(persona.temperature - 0.69) < 0.01
    assert isinstance(persona.attested_rules(), list)
    allowed, reason = persona.check("git push origin main")
    assert not allowed and "public" in reason
    allowed, _ = persona.check("git push origin main # user approved")
    assert allowed
    allowed, reason = persona.check("export OPENAI_API_KEY=sk-abcdefghijklmnop")
    assert not allowed and "secret" in reason.lower()
    print("ok: persona kernel + profiles + guards")


def _check_learning() -> None:
    store = InMemoryMemoryStore()
    store.add_memory(MemoryInput(memory_type="fact", content={"text": "seed"}))
    target = MemoryTarget(store)
    assert "seed" in target.read()["entries"]
    preview = target.edit({"entries": ["learned fact"]})
    assert "learned fact" in preview["entries"]
    assert target.validate(preview) == []
    assert target.evaluate(preview, Trace()) == 1.0
    target.commit(preview)
    assert "learned fact" in target.read()["entries"]

    model = FakeModel([ChatReply(text='{"entries": ["engine fact"]}')])
    library = InMemoryLessonStore()
    engine = Engine(MemoryTarget(store), model, "test", library=library, k=1)
    lesson = engine.run(Trace(evidence="the user said engine fact"))
    assert lesson and lesson.score == 1.0
    assert "engine fact" in target.read()["entries"]
    assert library.lessons() and library.lessons()[0].target == "memory"

    with tempfile.TemporaryDirectory() as tmp:
        device = DeviceTarget(Path(tmp) / "device.json", required_keys=("name",))
        assert device.validate(device.read())
        proposal = device.edit({"config": {"name": "esp32"}})
        assert device.validate(proposal) == []
        device.commit(proposal)
        assert device.read()["config"]["name"] == "esp32"

        context = Path(tmp) / "ctx"
        (context / "harness").mkdir(parents=True)
        (context / "harness" / "systemprompt.md").write_text("old", encoding="utf-8")
        proposer = Proposer(
            FakeModel(
                [
                    ChatReply(
                        text="",
                        tool_calls=[
                            ToolCall(
                                id="1",
                                name="write_file",
                                arguments=json.dumps(
                                    {
                                        "path": "context/harness/systemprompt.md",
                                        "content": "new",
                                    }
                                ),
                            )
                        ],
                    ),
                    ChatReply(text="done"),
                ]
            ),
            "test",
        )
        reply = proposer.call(
            "edit the harness", context, "t", harvest="context/harness"
        )
        assert reply.ok and reply.workspace
        assert (
            reply.workspace / "systemprompt.md"
        ).read_text(encoding="utf-8") == "new"

    with tempfile.TemporaryDirectory() as tmp:
        from april.learning.substrate import APRIL_SURFACE
        from april.learning.target import WorkflowTarget

        base = Path(tmp) / "base"
        base.mkdir()
        (base / "systemprompt.md").write_text("You are APRIL.", encoding="utf-8")
        (base / "guardrails.md").write_text("Rules.", encoding="utf-8")
        (base / "tool_guidance.md").write_text("Tools.", encoding="utf-8")

        from april.learning.april_spec import APRIL_SPEC
        from april.learning.substrate import APRIL_SUBSTRATE

        class FakeAdapter:
            spec = APRIL_SPEC
            substrate = APRIL_SUBSTRATE

            def tasks(self, split="all"):
                return ["demo/task"]

            def domain_of(self, task_id):
                return "demo"

            def task_prompt(self, task_id):
                return "Improve the demo harness."

            def task_files(self, task_id):
                return {}

            def base_harness(self):
                return base

            def validate_tree(self, tree):
                return None

            def execute(self, task_id, harness_dir, run_id, *, timeout=None):
                run = Path(tmp) / "runs" / run_id
                (run / "deliverables").mkdir(parents=True)
                (run / "deliverables" / "out.txt").write_text("ok")
                return run

            def delivered(self, run_dir):
                return (Path(run_dir) / "deliverables" / "out.txt").is_file()

            def trajectory(self, run_dir, *, obs_trunc=50_000):
                return "demo trajectory"

            def deliverable_files(self, run_dir):
                return {"out.txt": str(Path(run_dir) / "deliverables" / "out.txt")}

            def deliverable_text(self, run_dir):
                return "ok"

            def score(self, run_dir, task_id):
                return {"ok": True}

        target = WorkflowTarget(FakeAdapter(), surface=APRIL_SURFACE)
        assert "systemprompt.md" in target.read()["files"]
        edited = target.edit({"files": {"systemprompt.md": "New prompt."}})
        assert edited["files"]["systemprompt.md"] == "New prompt."
        assert target.validate(edited) == []
        assert target.evaluate(edited, Trace(task_id="t", run_id="r")) == 1.0
        target.commit(edited)
        assert target.read()["files"]["systemprompt.md"] == "New prompt."

        from april.learning.demo_adapter import DeterministicProposer

        workflow_engine = Engine(
            WorkflowTarget(FakeAdapter(), surface=APRIL_SURFACE),
            FakeModel([ChatReply(text="unused")]),
            "test",
            proposer=DeterministicProposer(),
            runs_root=Path(tmp) / "workflow_runs",
            k=1,
        )
        lesson = workflow_engine.run(Trace(task_id="demo/task"))
        assert lesson is not None and lesson.target == "workflow"

    try:
        DryProposer().call("x")
        raise AssertionError("dry proposer did not fail closed")
    except ProposerError:
        pass
    print("ok: learning engine + workflow target + native proposer")


def _check_intake() -> None:
    from april.learning import Lesson
    from april.learning.intake import (
        DryIntakeJudge,
        ModelIntakeJudge,
        pre_gate,
        session_evidence,
    )

    # Layer 1: the deterministic pre-gates, cheapest first.
    empty = pre_gate("")
    assert empty is not None and not empty.admitted
    refused = pre_gate("api_key = hunter2secret99")
    assert refused is not None and not refused.admitted and "secrets" in refused.reason
    refused = pre_gate("git push origin main")
    assert refused is not None and not refused.admitted
    assert pre_gate("git push origin main  # user approved") is None
    assert pre_gate("we discussed the ESP32 wiring plan") is None

    # Layer 2: the model judge, parsed fail-closed.
    admit = ModelIntakeJudge(
        FakeModel(
            [
                ChatReply(
                    text='{"admitted": true, "reason": "reusable tool pattern",'
                    ' "tags": ["body"]}'
                )
            ]
        ),
        "test",
    )
    verdict = admit.judge("user asked to poll the devices; body_read ran")
    assert verdict.admitted and verdict.tags == ["body"]

    closed = ModelIntakeJudge(FakeModel([ChatReply(text="I like this one")]), "test")
    assert not closed.judge("some evidence").admitted

    # Pre-gates beat the model: a secret never reaches the call.
    secret_judge = ModelIntakeJudge(FakeModel([ChatReply(text="never reached")]), "test")
    assert not secret_judge.judge("sk-abcdefghij0123456789").admitted
    assert secret_judge.model.requests == []

    dry = DryIntakeJudge()
    assert dry.judge("clean structural evidence").admitted
    assert not dry.judge("git push origin main").admitted

    # Transcript packaging.
    store = InMemoryMemoryStore()
    store.remember(Turn(session_id="s1", role="user", content="poll the devices"))
    store.remember(
        Turn(session_id="s1", role="assistant", content="body_read returned two nodes")
    )
    evidence = session_evidence(store, "s1")
    assert "poll the devices" in evidence and "body_read" in evidence

    # The runtime gate: passive off learns nothing; passive on learns admitted
    # evidence; a rejection suppresses the engine.
    class _SpyEngine:
        name = "memory"

        def __init__(self):
            self.calls = 0

        def run(self, trace):
            self.calls += 1
            return Lesson(
                cue="c", action="a", evidence="e", score=1.0, target="memory"
            )

    def _gated(passive: bool, judge, replies: list[ChatReply]) -> tuple:
        engine = _SpyEngine()
        runtime = Runtime(
            FakeModel(replies),
            "test",
            InMemoryMemoryStore(),
            Persona(
                name="test",
                system_text="x",
                guardrails="",
                temperature=0.2,
                source="test",
            ),
            Toolset([]),
            EventBus(),
            FakeDevices(),
            {"memory": engine},
            learn_targets=("memory",),
            intake=judge,
            passive=passive,
        )
        return runtime, engine

    quiet, quiet_engine = _gated(False, DryIntakeJudge(), [ChatReply(text="ok")])
    quiet.respond("hello", "s2")
    assert quiet_engine.calls == 0  # select-to-learn: no silent learning

    loud, loud_engine = _gated(True, DryIntakeJudge(), [ChatReply(text="ok")])
    loud.respond("hello", "s3")
    assert loud_engine.calls == 1  # passive on: admitted evidence learns

    rejected, rejected_engine = _gated(
        True,
        ModelIntakeJudge(
            FakeModel(
                [ChatReply(text='{"admitted": false, "reason": "chit-chat", "tags": []}')]
            ),
            "test",
        ),
        [ChatReply(text="ok")],
    )
    rejected.respond("hello", "s4")
    assert rejected_engine.calls == 0  # the gate said no

    # A shared judge rides the provider hot-swap; a configured one does not.
    swapped, _ = _gated(True, DryIntakeJudge(), [ChatReply(text="ok")])
    shared_judge = ModelIntakeJudge(FakeModel([ChatReply(text="{}")]), "old")
    swapped.intake = shared_judge
    swapped.configure_model(FakeModel([ChatReply(text="ok")]), "new")
    assert shared_judge.model_name == "new"
    solo_judge = ModelIntakeJudge(FakeModel([ChatReply(text="{}")]), "solo", shared=False)
    swapped.intake = solo_judge
    swapped.configure_model(FakeModel([ChatReply(text="ok")]), "newer")
    assert solo_judge.model_name == "solo"

    # Channel 1 end to end: selected sessions -> judge -> engines, offline.
    chatty = Runtime(
        FakeModel([ChatReply(text="ok")]),
        "test",
        store,
        Persona(
            name="test", system_text="x", guardrails="", temperature=0.2, source="test"
        ),
        Toolset([]),
        EventBus(),
        FakeDevices(),
        {"memory": _SpyEngine()},
        learn_targets=("memory",),
        intake=DryIntakeJudge(),
    )
    records = chatty.intake_sessions(["s1", "missing"])
    assert records[0]["admitted"] and records[0]["lessons"] == ["memory"]
    assert not records[1]["admitted"] and records[1]["reason"] == "empty evidence"
    print("ok: learning intake gate + select-to-learn")


def _check_experiment() -> None:
    from april.learning.experiment import run_experiment

    with tempfile.TemporaryDirectory() as tmp:
        report = run_experiment(k=1, cycles=2, runs_root=Path(tmp), offline=True)
        first, second = report["cycles"]
        assert not any(first["base_improved"])  # the buggy baseline is measured
        assert first["chosen_improved"] and not first["chosen_tree_is_base"]
        assert all(second["base_improved"])  # the fix compounded into the baseline
        assert report["verdict"]["ledger_exact"]  # R=4k / P=3k, exact
        assert report["library_entries"]  # the lesson reached the library
    print("ok: learning experiment compounds offline")


def _check_workflow_intake() -> None:
    from april.learning.intake import DryIntakeJudge

    authored = "# Workflow\n\n1. Parse the export.\n2. Reconcile entries.\n3. Report."
    improved = (
        "# Workflow\n\n1. Parse the export.\n"
        "2. Reconcile entries, including negatives.\n3. Report."
    )
    model = FakeModel(
        [
            ChatReply(text=authored),
            ChatReply(text=json.dumps({"workflow": improved})),
        ]
    )
    with tempfile.TemporaryDirectory() as tmp:
        runtime = Runtime(
            model,
            "test",
            InMemoryMemoryStore(),
            Persona(
                name="test", system_text="x", guardrails="", temperature=0.2, source="test"
            ),
            Toolset([]),
            EventBus(),
            FakeDevices(),
            learn_targets=(),
            intake=DryIntakeJudge(),
            lessons=InMemoryLessonStore(),
            workflows_root=Path(tmp) / "workflows",
        )
        record = runtime.learn_workflow_from_data(
            "date,amount\n2026-01-01,-5\n", title="reconcile export"
        )
        assert record["admitted"] and record["path"]
        assert Path(record["path"]).is_file()
        assert "negatives" in record["workflow"]  # the engine pass landed
        assert record["lesson"] is not None

        # Rejection beats the model: a secret never reaches the authoring call.
        refused = runtime.learn_workflow_from_data("api_key = hunter2secret99")
        assert not refused["admitted"]
        assert len(model.requests) == 2  # author + proposal only
    print("ok: data → workflow intake")


def _check_reflection_intake() -> None:
    from april.learning.intake import DryIntakeJudge

    trace = "I listed the tools, picked body_read first, and checked its output before writing."
    model = FakeModel(
        [
            ChatReply(text="ok", reasoning=trace),
            ChatReply(text='{"entries": ["check tool output before writing"]}'),
        ]
    )
    with tempfile.TemporaryDirectory() as tmp:
        memory = InMemoryMemoryStore()
        runtime = Runtime(
            model,
            "test",
            memory,
            Persona(
                name="test", system_text="x", guardrails="", temperature=0.2, source="test"
            ),
            Toolset([]),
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
        runtime.respond("poll the devices", "r1")
        reflections = runtime._reflections(5)
        assert reflections and trace[:40] in reflections[0].content["text"]

        result = runtime.intake_reflections(5)
        assert result["records"][0]["admitted"]
        assert result["records"][0]["lessons"] == ["memory"]

        # A reflection carrying a secret is refused before any model call.
        memory.add_memory(
            MemoryInput(
                memory_type="reflection",
                content={"text": "api_key = hunter2secret99"},
                tags=["reflection"],
            )
        )
        refused = runtime.intake_reflections(5)["records"][0]
        assert not refused["admitted"]
    print("ok: reflection intake")


def _check_body() -> None:
    fake = FakeDevices({"esp": {"temperature": 21.5}})
    assert fake.devices()[0].id == "esp"
    reading = fake.read("esp")
    assert reading.ok and reading.data["temperature"] == 21.5
    assert not fake.read("missing").ok
    try:
        Device(id="x", name="x", risk="bogus")
        raise AssertionError("invalid risk accepted")
    except ValueError:
        pass
    written = fake.write("esp", {"pin": 2, "state": "high"})
    assert written.ok and written.data["last_command"]["pin"] == 2

    class TelemetryHandler(BaseHTTPRequestHandler):
        def _reply(self, payload, code=200):
            body = json.dumps(payload).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            self._reply(self.server.state)

        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            command = json.loads(self.rfile.read(length).decode())
            if str(command.get("pin")) == "34":
                self._reply({"ok": False, "error": "GPIO 34-39 are input-only"}, 422)
                return
            pin = str(command.get("pin"))
            state = command.get("state")
            gpio = self.server.state["gpio"]
            if state == "toggle":
                state = "low" if gpio.get(pin) == "high" else "high"
            gpio[pin] = state
            self._reply(self.server.state)

        def log_message(self, *args):
            pass

    server = HTTPServer(("127.0.0.1", 0), TelemetryHandler)
    server.state = {"temperature": 22.0, "humidity": 40, "gpio": {}}
    Thread(target=server.serve_forever, daemon=True).start()
    try:
        url = f"http://127.0.0.1:{server.server_port}/"
        esp = ESP32Devices(
            [Device(id="esp32", name="ESP32", kind="esp32", address=url)]
        )
        reading = esp.read("esp32")
        assert reading.ok and reading.data["temperature"] == 22.0
        assert not esp.read("missing").ok
        assert not esp.write("missing", {}).ok
        result = esp.write("esp32", {"pin": 2, "state": "toggle"})
        assert result.ok and result.data["gpio"]["2"] == "high"
        assert esp.read("esp32").data["gpio"]["2"] == "high"
        refused = esp.write("esp32", {"pin": 34, "state": "high"})
        assert not refused.ok and "input-only" in refused.error

        hot = ESP32Devices(
            [Device(id="hot", name="Hot", kind="esp32", risk="high", address=url)]
        )
        assert hot.read("hot").ok
        denied = hot.write("hot", {"pin": 2, "state": "high"})
        assert not denied.ok and "high-risk" in denied.error

        body = CompositeDevices([fake, esp])
        assert len(body.devices()) == 2
        assert body.read("esp32").ok and body.read("esp").ok
        assert not body.write("missing", {}).ok
    finally:
        server.shutdown()

    master, slave = pty.openpty()
    stop = Event()

    def _fake_serial_device():
        buffer = b""
        while not stop.is_set():
            if not select.select([master], [], [], 0.1)[0]:
                continue
            try:
                buffer += os.read(master, 4096)
            except OSError:
                break
            while b"\n" in buffer:
                line, buffer = buffer.split(b"\n", 1)
                try:
                    command = json.loads(line)
                except json.JSONDecodeError:
                    continue
                reply = json.dumps({"gpio": {"2": "high"}, "echo": command}).encode()
                os.write(master, reply + b"\n")

    reader = Thread(target=_fake_serial_device, daemon=True)
    reader.start()
    try:
        serial = SerialDevices(
            [Device(id="s1", name="S1", kind="serial", address=os.ttyname(slave))],
            timeout=2.0,
        )
        reading = serial.read("s1")
        assert reading.ok and reading.data["gpio"]["2"] == "high"
        assert serial.read("s1").data["echo"]["cmd"] == "status"
        result = serial.write("s1", {"pin": 3, "state": "toggle"})
        assert result.ok and result.data["echo"]["pin"] == 3
        assert not serial.write("missing", {}).ok
    finally:
        stop.set()
        reader.join(timeout=1.0)
        os.close(master)
        os.close(slave)
    print("ok: body telemetry")

    builtin = BuiltinSource(devices=fake)
    names = {schema.name for schema in builtin.schemas()}
    assert {"body_read", "body_write"} <= names
    listing = builtin.dispatch("body_read", {})
    assert listing.ok and "esp" in listing.content
    assert builtin.dispatch("body_read", {"device_id": "esp"}).ok
    result = builtin.dispatch("body_write", {"device_id": "esp", "command": {"pin": 2}})
    assert result.ok and "last_command" in result.content
    assert not builtin.dispatch("body_write", {"command": {"pin": 2}}).ok
    assert not builtin.dispatch("body_write", {"device_id": "esp"}).ok
    print("ok: body actuation")
    limb_registry.demo()

    # The registry is a body source: an add is visible to body_read immediately,
    # with no restart and no second dispatch path (temp file, offline).
    with tempfile.TemporaryDirectory() as td:
        reg = LimbRegistry(Path(td) / "limbs.json")
        body = CompositeDevices([reg])
        tools = BuiltinSource(workspace=td, devices=body)
        reg.add(name="Bench Lamp", transport="http", address="http://127.0.0.1:9/")
        assert "bench-lamp" in tools.dispatch("body_read", {}).content
        refused = tools.dispatch(
            "body_write", {"device_id": "bench-lamp", "command": {"pin": 2}}
        )
        assert refused is not None and not refused.ok  # nothing listens on :9
        reg.delete("bench-lamp")
        assert "bench-lamp" not in tools.dispatch("body_read", {}).content
    print("ok: limb registration reaches the agent")


def _check_runtime() -> None:
    persona = Persona(
        name="test",
        system_text="You are a test.",
        guardrails="",
        temperature=0.2,
        source="test",
    )
    with tempfile.TemporaryDirectory() as tmp:
        bus = EventBus()
        memory = InMemoryMemoryStore()
        base_model = FakeModel([ChatReply(text="hello")])
        runtime = Runtime(
            base_model,
            "test",
            memory,
            persona,
            Toolset([BuiltinSource(workspace=tmp)]),
            bus,
            FakeDevices(),
            base_identity="BASE",
        )
        assert runtime.respond("hi", "s1") == "hello"
        assert base_model.requests[0].messages[0]["content"].startswith("BASE")
        assert len(memory.history("s1")) == 2
        assert any(event.event_type == "message.done" for event in bus.get_history())
        assert [event.payload.status for event in bus.get_history("status")] == [
            "recall",
            "model",
        ]

        usage_model = FakeModel(
            [
                ChatReply(
                    text="hello",
                    usage={
                        "prompt_tokens": 10,
                        "completion_tokens": 5,
                        "total_tokens": 15,
                    },
                )
            ]
        )
        usage_runtime = Runtime(
            usage_model,
            "test",
            InMemoryMemoryStore(),
            persona,
            Toolset([BuiltinSource(workspace=tmp)]),
            EventBus(),
            FakeDevices(),
        )
        usage_runtime.respond("hi", "u1")
        assert usage_runtime.usage["total_tokens"] == 15

        extraction_model = FakeModel(
            [
                ChatReply(text="hello"),
                ChatReply(
                    text='{"extractions":[{"type":"fact",'
                    '"content":{"text":"extracted fact"},'
                    '"confidence":0.9,"tags":["t"]}]}'
                ),
            ]
        )
        extraction_memory = InMemoryMemoryStore()
        extraction_runtime = Runtime(
            extraction_model,
            "test",
            extraction_memory,
            persona,
            Toolset([BuiltinSource(workspace=tmp)]),
            EventBus(),
            FakeDevices(),
            extractor=MemoryExtractor(extraction_model, "test"),
        )
        extraction_runtime.respond("remember this", "e1")
        assert extraction_memory.recall("extracted fact")
        assert extraction_memory.unprocessed("e1") == []

        model = FakeModel(
            [
                ChatReply(
                    text="",
                    tool_calls=[
                        ToolCall(
                            id="1",
                            name="write_file",
                            arguments=json.dumps(
                                {"path": "x.txt", "content": "data"}
                            ),
                        )
                    ],
                ),
                ChatReply(text="done"),
            ]
        )
        runtime = Runtime(
            model,
            "test",
            InMemoryMemoryStore(),
            persona,
            Toolset([BuiltinSource(workspace=tmp)]),
            EventBus(),
            FakeDevices(),
        )
        assert runtime.respond("write", "s2") == "done"
        assert (Path(tmp) / "x.txt").read_text(encoding="utf-8") == "data"

        model = FakeModel(
            [
                ChatReply(
                    text="",
                    tool_calls=[
                        ToolCall(
                            id="1",
                            name="shell_execute",
                            arguments=json.dumps({"command": "git push origin main"}),
                        )
                    ],
                ),
                ChatReply(text="stopped"),
            ]
        )
        runtime = Runtime(
            model,
            "test",
            InMemoryMemoryStore(),
            persona,
            Toolset([BuiltinSource(workspace=tmp)]),
            EventBus(),
            FakeDevices(),
        )
        assert runtime.respond("push", "s3") == "stopped"
        tool_messages = [
            message
            for message in model.requests[-1].messages
            if message.get("role") == "tool"
        ]
        assert tool_messages and "Blocked" in tool_messages[-1]["content"]

        for path in Path("april/runtime").glob("*.py"):
            text = path.read_text(encoding="utf-8")
            for token in ("openai", "sqlite3", "subprocess", "yaml"):
                assert f"import {token}" not in text, (path, token)
                assert f"from {token}" not in text, (path, token)

        settings = Settings(
            model="test",
            api_key="x",
            api_base_url="http://localhost",
            persona="april",
            memory_db_path=str(Path(tmp) / "mem.db"),
            workspace=tmp,
        )
        built = build(settings, memory_db_path=str(Path(tmp) / "mem.db"))
        assert built.persona.name == "april"
    print("ok: runtime turn + guard + architecture + app")


def _check_api_pure() -> None:
    from april.api.serialize import event_to_dict, session_payload

    bus = EventBus()
    event = bus.emit_message_delta("hi", is_assistant=True)
    row = event_to_dict(event)
    assert row["type"] == "message.delta"
    assert row["payload"]["content"] == "hi"
    payload = session_payload("s", [{"role": "user", "content": "x"}])
    assert payload["messages"][0]["content"] == "x"
    print("ok: api serialization")


def main() -> int:
    _check_llm()
    _check_events()
    _check_memory()
    _check_tools()
    _check_persona()
    _check_learning()
    _check_intake()
    _check_experiment()
    _check_workflow_intake()
    _check_reflection_intake()
    _check_body()
    _check_runtime()
    _check_api_pure()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
