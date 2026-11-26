import Foundation

struct DemoTurn: Sendable {
    var text: String
    var reasoning: ReasoningSummary?
    var activities: [ToolActivity]
    var blocked: BlockInfo?
    var artifacts: [ArtifactItem]

    init(
        text: String,
        reasoning: ReasoningSummary? = nil,
        activities: [ToolActivity] = [],
        blocked: BlockInfo? = nil,
        artifacts: [ArtifactItem] = []
    ) {
        self.text = text
        self.reasoning = reasoning
        self.activities = activities
        self.blocked = blocked
        self.artifacts = artifacts
    }
}

/// Fixtures are the only thing the app shows offline, and every screen says so.
/// Nothing here is presented as a live runtime fact.
enum MockData {
    // MARK: Persona

    static let aprilOcean = OceanVector(
        openness: 70, conscientiousness: 90, extraversion: 45,
        agreeableness: 88, neuroticism: 20
    )

    static let profiles: [OceanProfile] = [
        OceanProfile(name: "APRIL", ocean: aprilOcean),
        OceanProfile(
            name: "Ridealong",
            ocean: OceanVector(openness: 60, conscientiousness: 55, extraversion: 50, agreeableness: 85, neuroticism: 15)
        ),
        OceanProfile(
            name: "Facet Full",
            ocean: OceanVector(openness: 60, conscientiousness: 55, extraversion: 50, agreeableness: 85, neuroticism: 15)
        )
    ]

    // MARK: Sessions

    static let sessions: [ChatSession] = [
        ChatSession(id: "demo-hero", title: "ESP32 telemetry audit", date: ago(hours: 1), messageCount: 3, pinned: true),
        ChatSession(id: "demo-learning", title: "Harness² lesson review", date: ago(hours: 3), messageCount: 4),
        ChatSession(id: "demo-mcp", title: "MCP registry cleanup", date: ago(hours: 26), messageCount: 4),
        ChatSession(id: "demo-code", title: "Firmware diff for node-arm", date: ago(days: 2), messageCount: 4),
        ChatSession(id: "demo-persona", title: "Persona transfer gate check", date: ago(days: 4), messageCount: 2)
    ]

    static let transcripts: [String: [ChatMessage]] = [
        "demo-hero": heroTranscript,
        "demo-learning": learningTranscript,
        "demo-mcp": mcpTranscript,
        "demo-code": codeTranscript,
        "demo-persona": personaTranscript
    ]

    static let heroTranscript: [ChatMessage] = [
        ChatMessage(
            role: .user,
            text: "Poll the three ESP32 nodes, check the arm relay state, and tell me whether the env sensor is out of band.",
            date: ago(hours: 1, minutes: 2)
        ),
        ChatMessage(
            role: .assistant,
            text: heroReply,
            date: ago(hours: 1),
            activities: [
                ToolActivity(name: "shell_execute", summary: #"{"command": "python3 -m april"}"#, status: .ok, result: "ok: body telemetry", duration: 3.1),
                ToolActivity(name: "read_file", summary: #"{"path": "runs/device-audit.md"}"#, status: .ok, result: "2.1 kB", duration: 0.02),
                ToolActivity(name: "mcp__filesystem__read", summary: #"{"path": "firmware/node_arm/main.cpp"}"#, status: .ok, result: "1.8 kB", duration: 0.11)
            ],
            blocked: BlockInfo(
                kind: .publicAction,
                command: "git push origin main",
                reason: "Public action without an approval marker. The persona gate blocks it before dispatch.",
                recoverable: true
            ),
            artifacts: [auditArtifact],
            reasoning: ReasoningSummary(
                seconds: 3.8,
                candidates: 2,
                stages: ["Propose", "Validate", "Evaluate", "Commit"]
            )
        ),
        ChatMessage(
            role: .user,
            text: "Good. Leave the relay alone and keep the report local.",
            date: ago(hours: 1, minutes: -4)
        )
    ]

    static let heroReply = """
    Three nodes answered over wifi. **esp32-arm-03** is reachable but idle, and `node-env-02` is **one degree over** the comfort band I use for a workshop.

    ### Node sweep

    | Node | Risk | Reading | State |
    | --- | --- | --- | --- |
    | esp32-cam-01 | low | 24 fps · 24 ms | online |
    | esp32-env-02 | low | 29.1 °C · 1,720 lux | online |
    | esp32-arm-03 | high | servo 12° · 0.4 A | idle |

    The env node's payload is valid and monotonic:

    ```json
    { "node": "esp32-env-02", "temperature_c": 29.1, "lux": 1720, "humidity": 41 }
    ```

    I wrote the audit to `runs/device-audit.md` and left the relay untouched. The push was blocked by the persona gate, so the report stayed local — which is what you asked for.

    - Camera latency is stable across 40 frames.
    - The arm is high-risk, so no actuation was attempted without a confirmation path.
    - `temperature_c` crossed 28 °C at 14:06 and has not come back down.
    """

    static let learningTranscript: [ChatMessage] = [
        ChatMessage(role: .user, text: "What did the last learning run actually change, and did selection see the persona?", date: ago(hours: 3, minutes: 8)),
        ChatMessage(
            role: .assistant,
            text: """
            The last run targeted `memory` with **2 candidates**. One survived validation, scored `1.0`, and was committed.

            - The engine is `Propose → Validate → Evaluate → Commit` for `memory` and `device`.
            - The blind selector only runs on the `workflow` target, which needs an adapter wired into `build()`; the API does not wire one today.
            - The persona never reaches selection. `profile_id` and the OCEAN vector ride the lesson for retrieval, not for scoring.

            The lesson is in `runs/lessons.jsonl`:

            ```json
            {"cue":"memory: session","action":"{...}","score":1.0,"target":"memory"}
            ```
            """,
            date: ago(hours: 3),
            activities: [
                ToolActivity(name: "read_file", summary: #"{"path": "runs/lessons.jsonl"}"#, status: .ok, result: "3 lessons", duration: 0.01)
            ],
            reasoning: ReasoningSummary(seconds: 2.4, candidates: 2, stages: ["Propose", "Validate", "Evaluate", "Commit"])
        )
    ]

    static let mcpTranscript: [ChatMessage] = [
        ChatMessage(role: .user, text: "Which MCP servers are registered, and which one is disabled?", date: ago(hours: 26, minutes: 5)),
        ChatMessage(
            role: .assistant,
            text: """
            Three servers are in `APRIL_MCP_REGISTRY`:

            1. `keyless-mcp` — stdio, enabled, 6 tools.
            2. `filesystem` — stdio, enabled, 12 tools.
            3. `search` — http, **disabled** (`http://127.0.0.1:7801/mcp`).

            The registry API is file-backed; adding or removing a server never spawns it. `POST /api/mcp/servers/{id}/test` validates the record and, when probing is enabled, checks the endpoint.
            """,
            date: ago(hours: 26),
            activities: [
                ToolActivity(name: "mcp__keyless__list", summary: "{}", status: .ok, result: "6 tools", duration: 0.42)
            ]
        )
    ]

    static let codeTranscript: [ChatMessage] = [
        ChatMessage(role: .user, text: "Show me the node-arm firmware diff and flag anything risky.", date: ago(hours: 1, days: 2)),
        ChatMessage(
            role: .assistant,
            text: """
            One file changed, **+12 −3**, all in `firmware/node_arm/main.cpp`.

            ```diff
            -  servo.write(0);
            +  if (relayArmed) {
            +    servo.write(12);
            +  }
            ```

            The guard is correct, but the relay state is read once at boot. If the arm is re-armed over wifi, the servo will not move until the next reset. That is a firmware change, not a UI one.

            - No secrets in the diff.
            - No new dependencies.
            - The high-risk path still needs a confirmation gate before the relay is armed.
            """,
            date: ago(days: 2),
            activities: [
                ToolActivity(name: "read_file", summary: #"{"path": "firmware/node_arm/main.cpp"}"#, status: .ok, result: "1.8 kB", duration: 0.02)
            ]
        )
    ]

    static let personaTranscript: [ChatMessage] = [
        ChatMessage(role: .user, text: "Would the verifier profile inherit lessons learned under APRIL?", date: ago(days: 4)),
        ChatMessage(
            role: .assistant,
            text: """
            Measured cosine is **0.9111** between `april` and `verifier`, below the `0.95` floor, so non-transferable lessons are withheld. Lessons marked `transferable: true` still surface.

            Profile switching is read-only in this build: profiles are files resolved at runtime start. Editing them from the app needs a validated write route.
            """,
            date: ago(days: 4)
        )
    ]

    static let slashHelp = """
    Local commands handled by the client (nothing is sent to the model):

    - `/body`, `/learning`, `/workflows`, `/mcp`, `/memory`, `/code`, `/home` — switch tabs
    - `/new` or `/clear` — start a session
    - `/help` — this list

    Anything else — including `/probe` — is sent as a normal prompt.
    """

    // MARK: Body

    static let devices: [ESP32DeviceNode] = [
        ESP32DeviceNode(
            id: "esp32-cam-01",
            name: "ESP32-CAM-01",
            kind: "camera",
            risk: "low",
            online: true,
            address: "http://esp32-cam-01.local/telemetry",
            metrics: [
                DeviceMetric(label: "fps", value: "24", icon: "video"),
                DeviceMetric(label: "frame", value: "24 ms", icon: "timer"),
                DeviceMetric(label: "frames", value: "18.2k", icon: "photo.stack")
            ],
            sparkline: [18, 20, 19, 23, 22, 24, 21, 23, 24, 24, 22, 25, 24, 23, 24, 24, 26, 23, 24, 24]
        ),
        ESP32DeviceNode(
            id: "esp32-env-02",
            name: "ESP32-ENV-02",
            kind: "sensor",
            risk: "low",
            online: true,
            address: "http://esp32-env-02.local/telemetry",
            metrics: [
                DeviceMetric(label: "temp", value: "29.1 °C", icon: "thermometer"),
                DeviceMetric(label: "light", value: "1,720 lux", icon: "sun.max"),
                DeviceMetric(label: "humidity", value: "41 %", icon: "drop")
            ],
            sparkline: [26, 26.4, 26.8, 27.1, 27.6, 28.0, 28.2, 28.6, 28.9, 29.1, 29.0, 29.1, 29.2, 29.1, 29.0, 29.1, 29.3, 29.2, 29.1, 29.1]
        ),
        ESP32DeviceNode(
            id: "esp32-arm-03",
            name: "ESP32-ARM-03",
            kind: "actuator",
            risk: "high",
            online: true,
            address: "http://esp32-arm-03.local/telemetry",
            metrics: [
                DeviceMetric(label: "servo", value: "12°", icon: "gearshape.2"),
                DeviceMetric(label: "current", value: "0.4 A", icon: "bolt"),
                DeviceMetric(label: "state", value: "idle", icon: "pause.circle")
            ],
            sparkline: [0, 0, 1, 1, 0, 0, 2, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0]
        )
    ]

    static let deviceEvents: [RunEvent] = [
        RunEvent(type: "telemetry", message: #"esp32-env-02 {"temperature_c": 29.1, "lux": 1720}"#),
        RunEvent(type: "status", message: "esp32-cam-01 frame 18,204 · 24 ms"),
        RunEvent(type: "telemetry", message: #"esp32-arm-03 {"servo_deg": 12, "current_a": 0.4, "armed": false}"#),
        RunEvent(type: "log", message: "body.read: 3/3 devices answered"),
        RunEvent(type: "telemetry", message: #"esp32-env-02 {"temperature_c": 29.1, "humidity": 41}"#),
        RunEvent(type: "status", message: "risk policy: esp32-arm-03 is high-risk; actuation not wired")
    ]

    // MARK: Learning

    static let lessons: [LessonItem] = [
        LessonItem(
            cue: "device: session",
            action: #"{"config":{"name":"esp32-env-02","band_c":[18,28]}}"#,
            evidence: "The env node reported 29.1 °C; the audit flagged it against a 28 °C ceiling.",
            score: 1.0,
            target: "device",
            date: ago(hours: 1)
        ),
        LessonItem(
            cue: "memory: session",
            action: #"{"entries":["The workshop comfort band is 18–28 °C."]}"#,
            evidence: "Two sessions referenced the same band; extraction kept one canonical fact.",
            score: 1.0,
            target: "memory",
            date: ago(hours: 3)
        ),
        LessonItem(
            cue: "workflow: demo/task",
            action: "schedule.run_task",
            evidence: "Full propose/probe/compose loop on the workflow target; not reachable from the API yet.",
            score: 1.0,
            target: "workflow",
            date: ago(days: 2)
        )
    ]

    // MARK: Workflows

    static let workflows: [AIWorkflow] = [
        AIWorkflow(
            name: "Morning node sweep",
            summary: "Read every ESP32 node, compare readings against the workshop band, and write one audit.",
            mode: "Sequential",
            steps: [
                WorkflowStep(title: "Read telemetry", kind: "device", detail: "GET every address in APRIL_ESP32_DEVICES", icon: "cpu"),
                WorkflowStep(title: "Evaluate bands", kind: "logic", detail: "Temperature 18–28 °C · lux 200–2000", icon: "slider.horizontal.3"),
                WorkflowStep(title: "Write audit", kind: "file", detail: "runs/device-audit.md", icon: "doc.badge.plus")
            ]
        ),
        AIWorkflow(
            name: "Lesson distillation",
            summary: "Turn the last session's tool trace into one reviewable lesson per target.",
            mode: "Iterative",
            steps: [
                WorkflowStep(title: "Recall turn", kind: "memory", detail: "Last 20 messages + recalled facts", icon: "memorychip"),
                WorkflowStep(title: "Propose", kind: "model", detail: "One JSON candidate per learning target", icon: "sparkles"),
                WorkflowStep(title: "Validate + evaluate", kind: "engine", detail: "Target schema, then score", icon: "checklist")
            ]
        ),
        AIWorkflow(
            name: "Firmware diff review",
            summary: "Read the working tree, flag risky hunks, and draft a PR note.",
            mode: "Parallel",
            steps: [
                WorkflowStep(title: "List changes", kind: "file", detail: "git status --porcelain", icon: "list.bullet.rectangle"),
                WorkflowStep(title: "Review hunks", kind: "subagent", detail: "writer profile · read-only", icon: "person.2"),
                WorkflowStep(title: "Draft note", kind: "model", detail: "Summary + risks, no push", icon: "text.document")
            ]
        )
    ]

    // MARK: Tools & MCP

    static let mcpServers: [MCPServerItem] = [
        MCPServerItem(id: "keyless-mcp", name: "keyless-mcp", transport: "stdio", command: "uvx keyless-mcp", url: "", enabled: true, tools: 6),
        MCPServerItem(id: "filesystem", name: "filesystem", transport: "stdio", command: "npx @modelcontextprotocol/server-filesystem", url: "", enabled: true, tools: 12),
        MCPServerItem(id: "search", name: "search", transport: "http", command: "", url: "http://127.0.0.1:7801/mcp", enabled: false, tools: 3)
    ]

    static let tools: [ToolItem] = [
        ToolItem(name: "shell_execute", description: "Run a shell command in the workspace and return its echoed output."),
        ToolItem(name: "read_file", description: "Read a UTF-8 file inside the workspace."),
        ToolItem(name: "write_file", description: "Write a file inside the workspace."),
        ToolItem(name: "list_dir", description: "List one directory inside the workspace."),
        ToolItem(name: "load_skill", description: "Load a skill's instructions by name."),
        ToolItem(name: "run_subagent", description: "Run a named subagent profile over a task."),
        ToolItem(name: "mcp__filesystem__read", description: "Read a file through the filesystem MCP server.")
    ]

    static let skills: [SkillItem] = [
        SkillItem(name: "device-audit", description: "Poll networked devices and write a fail-closed audit.", scope: "module:body"),
        SkillItem(name: "learning", description: "Operate the propose/validate/evaluate/commit engine.", scope: "module:learning"),
        SkillItem(name: "ui", description: "Apply the grey/white token system and motion rules.", scope: "user"),
        SkillItem(name: "workspace-notes", description: "Keep the repo's decision log current.", scope: "user")
    ]

    // MARK: Memory

    static let patterns: [MemoryPattern] = [
        MemoryPattern(id: 1, pattern: "read_file → shell_execute → read_file", tools: ["read_file", "shell_execute"], occurrences: 8, status: "approved", date: ago(hours: 2)),
        MemoryPattern(id: 2, pattern: "shell_execute → write_file", tools: ["shell_execute", "write_file"], occurrences: 5, status: "candidate", date: ago(hours: 6)),
        MemoryPattern(id: 3, pattern: "load_skill → run_subagent", tools: ["load_skill", "run_subagent"], occurrences: 3, status: "candidate", date: ago(days: 1)),
        MemoryPattern(id: 4, pattern: "read_file → mcp__filesystem__read", tools: ["read_file", "mcp__filesystem__read"], occurrences: 2, status: "rejected", date: ago(days: 3))
    ]

    // MARK: Code

    static let workspaceTree: [WorkspaceFile] = [
        WorkspaceFile(
            path: "firmware", name: "firmware", isDirectory: true,
            children: [
                WorkspaceFile(
                    path: "firmware/node_arm", name: "node_arm", isDirectory: true,
                    children: [
                        WorkspaceFile(path: "firmware/node_arm/main.cpp", name: "main.cpp", isDirectory: false),
                        WorkspaceFile(path: "firmware/node_arm/platformio.ini", name: "platformio.ini", isDirectory: false)
                    ]
                )
            ]
        ),
        WorkspaceFile(
            path: "april", name: "april", isDirectory: true,
            children: [
                WorkspaceFile(path: "april/api", name: "api", isDirectory: true, children: [
                    WorkspaceFile(path: "april/api/app.py", name: "app.py", isDirectory: false)
                ]),
                WorkspaceFile(path: "april/body", name: "body", isDirectory: true, children: [
                    WorkspaceFile(path: "april/body/esp32.py", name: "esp32.py", isDirectory: false)
                ])
            ]
        ),
        WorkspaceFile(path: "docs", name: "docs", isDirectory: true, children: [
            WorkspaceFile(path: "docs/frontend.md", name: "frontend.md", isDirectory: false)
        ])
    ]

    static let diffs: [DiffFile] = [
        DiffFile(
            path: "firmware/node_arm/main.cpp",
            additions: 12,
            deletions: 3,
            lines: [
                DiffLine(kind: .header, text: "@@ -18,9 +18,18 @@ void setup()"),
                DiffLine(kind: .context, text: "  pinMode(RELAY_PIN, OUTPUT);"),
                DiffLine(kind: .context, text: "  servo.attach(SERVO_PIN);"),
                DiffLine(kind: .removal, text: "  servo.write(0);"),
                DiffLine(kind: .addition, text: "  if (relayArmed) {"),
                DiffLine(kind: .addition, text: "    servo.write(12);"),
                DiffLine(kind: .addition, text: "  }"),
                DiffLine(kind: .context, text: "  server.on(\"/telemetry\", handleTelemetry);"),
                DiffLine(kind: .context, text: "  server.begin();"),
                DiffLine(kind: .header, text: "@@ -44,6 +53,12 @@ void handleTelemetry()"),
                DiffLine(kind: .context, text: "  doc[\"servo_deg\"] = servo.read();"),
                DiffLine(kind: .addition, text: "  doc[\"relay_armed\"] = relayArmed;"),
                DiffLine(kind: .addition, text: "  doc[\"risk\"] = \"high\";"),
                DiffLine(kind: .addition, text: "  // actuation stays behind a confirmation gate"),
                DiffLine(kind: .context, text: "  serializeJson(doc, server.client());")
            ]
        ),
        DiffFile(
            path: "april/body/esp32.py",
            additions: 4,
            deletions: 1,
            lines: [
                DiffLine(kind: .header, text: "@@ -26,7 +26,10 @@ def read(self, device_id: str) -> Telemetry:"),
                DiffLine(kind: .context, text: "        try:"),
                DiffLine(kind: .context, text: "            with urllib.request.urlopen(device.address, timeout=self.timeout) as response:"),
                DiffLine(kind: .removal, text: "                raw = response.read().decode(\"utf-8\")"),
                DiffLine(kind: .addition, text: "                raw = response.read().decode(\"utf-8\", \"replace\")"),
                DiffLine(kind: .context, text: "            payload = json.loads(raw)"),
                DiffLine(kind: .addition, text: "        except json.JSONDecodeError as exc:"),
                DiffLine(kind: .addition, text: "            return Telemetry(device_id=device_id, ok=False, error=str(exc))")
            ]
        )
    ]

    static let firmwareCode = """
    #include <WiFi.h>
    #include <ESP32Servo.h>
    #include <ArduinoJson.h>
    #include <WebServer.h>

    constexpr int RELAY_PIN = 26;
    constexpr int SERVO_PIN = 18;

    Servo servo;
    WebServer server(80);
    bool relayArmed = false;

    void handleTelemetry() {
      StaticJsonDocument<256> doc;
      doc["node"] = "esp32-arm-03";
      doc["servo_deg"] = servo.read();
      doc["relay_armed"] = relayArmed;
      doc["risk"] = "high";
      // actuation stays behind a confirmation gate
      String out;
      serializeJson(doc, out);
      server.send(200, "application/json", out);
    }

    void setup() {
      pinMode(RELAY_PIN, OUTPUT);
      servo.attach(SERVO_PIN);
      if (relayArmed) {
        servo.write(12);
      }
      server.on("/telemetry", handleTelemetry);
      server.begin();
    }
    """

    // MARK: Canned turns

    static func reply(for prompt: String) -> DemoTurn {
        let text = prompt.lowercased()
        if text.contains("esp") || text.contains("node") || text.contains("body") || text.contains("telemetry") {
            return bodyTurn
        }
        if text.contains("harness") || text.contains("learn") || text.contains("lesson") || text.contains("probe") {
            return learningTurn
        }
        if text.contains("workflow") || text.contains("subagent") || text.contains("pipeline") {
            return workflowTurn
        }
        if text.contains("mcp") || text.contains("tool") || text.contains("skill") {
            return toolsTurn
        }
        if text.contains("code") || text.contains("diff") || text.contains("file") || text.contains("firmware") {
            return codeTurn
        }
        if text.contains("persona") || text.contains("ocean") || text.contains("memory") {
            return personaTurn
        }
        return defaultTurn
    }

    static var defaultTurn: DemoTurn {
        DemoTurn(
            text: """
            Demo mode is on — there is no runtime on `127.0.0.1:8000`, so this reply is a fixture, not a model call.

            Start the real front door from the repo:

            ```bash
            python3 -m april.cli.main --api
            ```

            Then hit **Reconnect** in the runtime pill. The app reads `/healthz`, `/api/chat` (SSE), `/api/events`, sessions, tools, skills, MCP, and patterns.

            What is **not** wired, and is labelled as such in the UI:

            - Body telemetry has no route yet.
            - Chat is a single delta per model turn, not token streaming.
            - Stop cancels the client stream; the runtime may still finish the turn.
            """,
            reasoning: ReasoningSummary(seconds: 1.2, candidates: 1, stages: ["Route", "Compose"]),
            activities: [
                ToolActivity(name: "runtime.probe", summary: "GET /healthz", status: .failed, result: "connection refused")
            ]
        )
    }

    static var bodyTurn: DemoTurn {
        DemoTurn(
            text: """
            I read the three nodes. **esp32-env-02 is 1.1 °C over** the 28 °C workshop ceiling; the other two are nominal.

            | Node | Risk | Reading |
            | --- | --- | --- |
            | esp32-cam-01 | low | 24 fps · 24 ms |
            | esp32-env-02 | low | 29.1 °C · 1,720 lux |
            | esp32-arm-03 | high | servo 12° · idle |

            ```json
            { "node": "esp32-env-02", "temperature_c": 29.1, "lux": 1720 }
            ```

            The arm is high-risk, so I did not touch the relay. Ventilation first; if the temperature keeps climbing, I can draft a workflow that runs a sweep every ten minutes.

            This tab is still read-only: `april/body/esp32.py` exposes telemetry and no actuation path.
            """,
            reasoning: ReasoningSummary(seconds: 2.1, candidates: 1, stages: ["Read", "Compare", "Report"]),
            activities: [
                ToolActivity(name: "shell_execute", summary: #"{"command": "python3 -m april"}"#, status: .ok, result: "ok: body telemetry", duration: 2.7),
                ToolActivity(name: "read_file", summary: #"{"path": "runs/device-audit.md"}"#, status: .ok, result: "2.1 kB", duration: 0.01)
            ],
            artifacts: [auditArtifact]
        )
    }

    static var learningTurn: DemoTurn {
        DemoTurn(
            text: """
            The engine for `memory` and `device` is **Propose → Validate → Evaluate → Commit**, with `k` candidates and the highest score winning. Two things are commonly conflated:

            - **Probe** and **blind selection** belong to the `workflow` target (`schedule.run_task`), not the two default targets.
            - That path needs an adapter passed into `build()`, and the API does not pass one today.

            The lesson trail is real and lives in `runs/lessons.jsonl`:

            ```json
            {"cue":"memory: session","action":"{...}","score":1.0,"target":"memory"}
            ```

            So the Learning tab can show lessons today; a candidate matrix needs the engine to return its candidates first.
            """,
            reasoning: ReasoningSummary(seconds: 2.4, candidates: 2, stages: ["Propose", "Validate", "Evaluate", "Commit"]),
            activities: [
                ToolActivity(name: "read_file", summary: #"{"path": "runs/lessons.jsonl"}"#, status: .ok, result: "3 lessons", duration: 0.01)
            ]
        )
    }

    static var workflowTurn: DemoTurn {
        DemoTurn(
            text: """
            The workflow tab is a **preview**, not a runner. There is no workflow engine wired into the API, and `Sequential / Iterative / Parallel` are not primitives that exist in `april/tools/subagents` — there is a `SubagentRunner` and a background `SubagentManager`.

            What is real today:

            1. Subagent profiles load from `.zcode/agents/*.md`.
            2. `run_subagent` executes one profile with a bounded model/tool loop.
            3. Workspace hooks are untrusted unless `APRIL_TRUST_WORKSPACE_HOOKS=1` at load.

            A runner would need a `WorkflowTarget` adapter in `build()` and a route to start a run. Until then, the cards here describe intended pipelines and execute nothing.
            """,
            reasoning: ReasoningSummary(seconds: 1.6, candidates: 1, stages: ["Inspect", "Explain"]),
            activities: [
                ToolActivity(name: "read_file", summary: #"{"path": "april/app.py"}"#, status: .ok, result: "100 lines", duration: 0.01)
            ]
        )
    }

    static var toolsTurn: DemoTurn {
        DemoTurn(
            text: """
            The registry is the part of this app with full CRUD:

            - `GET /api/mcp/servers` lists records; `POST`, `PATCH`, `DELETE` mutate the file.
            - `POST /api/mcp/servers/{id}/test` validates the record and optionally probes it.
            - `GET /api/tools` returns **name + description** only; the full schema is available to the model, not to this route.

            Three servers are registered right now. `search` is disabled and points at `http://127.0.0.1:7801/mcp`.

            Hook trust is **not** a runtime toggle. It is read from `APRIL_TRUST_WORKSPACE_HOOKS` when the hook set loads, so this screen shows it, it does not flip it.
            """,
            reasoning: ReasoningSummary(seconds: 1.4, candidates: 1, stages: ["List", "Explain"]),
            activities: [
                ToolActivity(name: "mcp__filesystem__list", summary: "{}", status: .ok, result: "12 tools", duration: 0.3)
            ]
        )
    }

    static var codeTurn: DemoTurn {
        DemoTurn(
            text: """
            `firmware/node_arm/main.cpp` is **+12 −3**. The changed guard is sound:

            ```cpp
            if (relayArmed) {
              servo.write(12);
            }
            ```

            Two notes:

            - `relayArmed` is read once in `setup()`. A wifi re-arm will not move the servo until reset.
            - The high-risk path still has no confirmation gate; the firmware comment says so.

            The Code tab is read-only in this build: there is no workspace or git route in `april/api`, so the tree and diff are fixtures.
            """,
            reasoning: ReasoningSummary(seconds: 2.0, candidates: 1, stages: ["Read", "Review"]),
            activities: [
                ToolActivity(name: "read_file", summary: #"{"path": "firmware/node_arm/main.cpp"}"#, status: .ok, result: "1.8 kB", duration: 0.02)
            ]
        )
    }

    static var personaTurn: DemoTurn {
        DemoTurn(
            text: """
            APRIL sits at **O 70 · C 90 · E 45 · A 88 · N 20**, which derives sampling temperature **0.69**. The persona is a constraint layer: it shapes proposals and blocks two machine-decidable things — unapproved public actions and secrets — and never reaches the blind selector.

            Lesson transfer uses cosine over `ocean / 100` with a **0.95** floor:

            | Pair | Cosine | Result |
            | --- | --- | --- |
            | april ↔ user | 0.9667 | transfer |
            | april ↔ verifier | 0.9111 | gated |

            The sliders here are a local preview. Writing a profile changes temperature and guardrails, so it needs a validated write route before this becomes editable.
            """,
            reasoning: ReasoningSummary(seconds: 1.8, candidates: 1, stages: ["Read profile", "Derive"]),
            activities: [
                ToolActivity(name: "read_file", summary: #"{"path": "profiles/april.json"}"#, status: .ok, result: "70/90/45/88/20", duration: 0.01)
            ]
        )
    }

    static let auditArtifact = ArtifactItem(
        name: "device-audit.md",
        kind: "Report",
        language: "markdown",
        preview: """
        # Device audit · 2026-11-26

        | Node | Risk | Reading | State |
        | --- | --- | --- | --- |
        | esp32-cam-01 | low | 24 fps · 24 ms | online |
        | esp32-env-02 | low | 29.1 °C · 1,720 lux | out of band |
        | esp32-arm-03 | high | servo 12° · idle | online |

        No actuation attempted. Push blocked by the persona gate; report kept local.
        """,
        detail: """
        # Device audit · 2026-11-26

        | Node | Risk | Reading | State |
        | --- | --- | --- | --- |
        | esp32-cam-01 | low | 24 fps · 24 ms | online |
        | esp32-env-02 | low | 29.1 °C · 1,720 lux | out of band |
        | esp32-arm-03 | high | servo 12° · idle | online |

        ## Findings

        - `esp32-env-02` crossed the 28 °C workshop ceiling at 14:06 and stayed above it.
        - `esp32-cam-01` frame latency is stable at 24 ms across 40 frames.
        - `esp32-arm-03` is high-risk and idle. No actuation was attempted.

        ## Actions

        - Wrote this report to `runs/device-audit.md`.
        - Did not push. `git push origin main` was blocked by the persona gate.
        """
    )

    // MARK: Time

    private static func ago(hours: Double = 0, days: Double = 0, minutes: Double = 0) -> Date {
        Date().addingTimeInterval(-(hours * 3600 + days * 86400 + minutes * 60))
    }
}
