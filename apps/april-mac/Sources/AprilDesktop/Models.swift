import AppKit
import Foundation
import Observation

// MARK: - Navigation

enum TopDockTab: String, CaseIterable, Identifiable, Sendable {
    case home, body, learning, workflows, tools, memory, code

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .body: "Body"
        case .learning: "Learning"
        case .workflows: "Workflows"
        case .tools: "Tools & MCP"
        case .memory: "Memory & Persona"
        case .code: "Code"
        }
    }

    var shortTitle: String {
        switch self {
        case .tools: "Tools"
        case .memory: "Memory"
        default: title
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .body: "cpu"
        case .learning: "brain.head.profile"
        case .workflows: "arrow.triangle.branch"
        case .tools: "wrench.and.screwdriver"
        case .memory: "memorychip"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }

    var shortcut: String { String((Self.allCases.firstIndex(of: self) ?? 0) + 1) }
}

enum RuntimeMode: String, Sendable {
    case probing, live, demo

    var isLive: Bool { self == .live }
}

enum ThemeMode: String, CaseIterable, Identifiable, Sendable {
    case light, dark
    var id: String { rawValue }
    var label: String { self == .light ? "Light" : "Dark" }
    var icon: String { self == .light ? "sun.max" : "moon" }
}

// MARK: - Chat model

enum ChatRole: Sendable { case user, assistant }

struct ChatMessage: Identifiable, Sendable {
    var id = UUID()
    var role: ChatRole
    var text: String
    var date = Date()
    var activities: [ToolActivity] = []
    var blocked: BlockInfo?
    var artifacts: [ArtifactItem] = []
    /// What the runtime is doing right now; empty when idle.
    var phase = ""
    /// The real steps this turn took, oldest first.
    var steps: [TurnStep] = []
    var attachments: [Attachment] = []
    var isStreaming = false
    var interrupted = false
}

struct TurnStep: Identifiable, Sendable {
    var id = UUID()
    var title: String
    var detail = ""
    var date = Date()
}

/// One line per backend status event, in the order the runtime does the work.
enum TurnPhase {
    static func text(_ payload: [String: Any]) -> String {
        let meta = payload["metadata"] as? [String: Any] ?? [:]
        switch payload["status"] as? String ?? "" {
        case "recall":
            let memories = meta["memories"] as? Int ?? 0
            let turns = meta["history"] as? Int ?? 0
            return memories > 0
                ? "Recalled \(memories) memories · \(turns) turns"
                : "No memories yet · \(turns) turns"
        case "model":
            let model = meta["model"] as? String ?? "the model"
            let step = meta["step"] as? Int ?? 1
            return step <= 1 ? "Asking \(model)" : "Reading the tool result"
        case "extract":
            return "Saving \(meta["messages"] as? Int ?? 0) messages to memory"
        case "learn":
            return "Learning · \(meta["target"] as? String ?? "engine")"
        default:
            return payload["status"] as? String ?? "working"
        }
    }
}

struct ChatSession: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var date: Date
    var messageCount: Int = 0
    var pinned: Bool = false
    var archived: Bool = false
}

struct ToolActivity: Identifiable, Sendable {
    var id = UUID()
    var name: String
    var summary: String
    var status: ToolStatus = .running
    var result: String = ""
    var startedAt = Date()
    var duration: TimeInterval = 0
}

enum ToolStatus: Sendable {
    case running, ok, failed, blocked

    var color: String {
        switch self {
        case .running: "cyan"
        case .ok: "green"
        case .failed: "red"
        case .blocked: "magenta"
        }
    }
}

enum BlockKind: Sendable {
    case publicAction, secret, hook, hardware
}

struct BlockInfo: Sendable {
    var kind: BlockKind
    var command: String
    var reason: String
    var recoverable: Bool
}

struct ArtifactItem: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var kind: String
    var language: String
    var preview: String
    var detail: String
}

struct Attachment: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var kind: AttachmentKind
    var path: String
}

enum AttachmentKind: Sendable {
    case file, image, device, workflow

    var icon: String {
        switch self {
        case .file: "doc"
        case .image: "photo"
        case .device: "cpu"
        case .workflow: "arrow.triangle.branch"
        }
    }
}

// MARK: - Body

struct DeviceMetric: Identifiable, Hashable, Sendable {
    var id = UUID()
    var label: String
    var value: String
    var icon: String
}

struct ESP32DeviceNode: Identifiable, Sendable {
    var id: String
    var name: String
    var kind: String
    var risk: String
    var online: Bool
    var address: String
    var metrics: [DeviceMetric]
    var sparkline: [Double]
    var framePreview: String?
    /// `false` until a probe has answered: an unchecked node is not "offline".
    var checked: Bool = true
    var telemetry: String = ""
    var error: String?
    /// "registry" (added in the app), "env" (deployment config) or "demo".
    var source: String = "demo"
    var removable: Bool = false
}

// MARK: - Learning

struct LessonItem: Identifiable, Sendable {
    var id = UUID()
    var cue: String
    var action: String
    var evidence: String
    var score: Double
    var target: String
    var date: Date
}

// MARK: - Workflows

struct WorkflowStep: Identifiable, Sendable {
    var id = UUID()
    var title: String
    var kind: String
    var detail: String
    var icon: String
}

struct AIWorkflow: Identifiable, Sendable {
    var id = UUID()
    var name: String
    var summary: String
    var mode: String
    var steps: [WorkflowStep]
}

// MARK: - Tools

struct MCPServerItem: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var transport: String
    var command: String
    var url: String
    var enabled: Bool
    var tools: Int
}

struct ToolItem: Identifiable, Hashable, Sendable {
    var id: String { name }
    var name: String
    var description: String
}

struct SkillItem: Identifiable, Hashable, Sendable {
    var id: String { name }
    var name: String
    var description: String
    var scope: String
}

// MARK: - Memory & persona

struct MemoryPattern: Identifiable, Sendable {
    var id: Int
    var pattern: String
    var tools: [String]
    var occurrences: Int
    var status: String
    var date: Date
}

/// The live LLM provider. The key is never returned by the API — only whether one is set.
struct LLMSettings: Sendable {
    var provider: String = "openai"
    var baseURL: String = ""
    var model: String = ""
    var keySet: Bool = false

    static let empty = LLMSettings()
}

struct OceanVector: Hashable, Sendable {
    var openness: Int
    var conscientiousness: Int
    var extraversion: Int
    var agreeableness: Int
    var neuroticism: Int

    var temperature: Double {
        0.2 + 0.7 * Double(openness) / 100
    }

    var values: [Double] {
        [
            Double(openness), Double(conscientiousness), Double(extraversion),
            Double(agreeableness), Double(neuroticism)
        ]
    }
}

struct OceanProfile: Identifiable, Hashable, Sendable {
    var id: String { name }
    var name: String
    var ocean: OceanVector
}

// MARK: - Code

struct DiffLine: Identifiable, Sendable {
    var id = UUID()
    var kind: DiffKind
    var text: String
}

enum DiffKind: Sendable { case context, addition, removal, header }

struct DiffFile: Identifiable, Sendable {
    var id: String { path }
    var path: String
    var additions: Int
    var deletions: Int
    var lines: [DiffLine]
}

struct WorkspaceFile: Identifiable, Sendable {
    var id: String { path }
    var path: String
    var name: String
    var isDirectory: Bool
    var children: [WorkspaceFile] = []
}

// MARK: - Runtime telemetry

struct RunEvent: Identifiable, Sendable {
    var id = UUID()
    var type: String
    var message: String
    var date = Date()
}

struct UsageInfo: Sendable {
    var prompt = 0
    var completion = 0
    var total = 0
    var calls = 0
    var cost = 0.0

    static let zero = UsageInfo()
}

// MARK: - Palette

enum PaletteFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case sessions = "Sessions"
    case devices = "Devices"
    case lessons = "Lessons"
    case workflows = "Workflows"
    case code = "Code"

    var id: String { rawValue }
}

enum PaletteKind: Sendable {
    case tab, session, tool, skill, lesson, device, workflow, file
}

struct PaletteItem: Identifiable, Sendable {
    var id: String
    var title: String
    var subtitle: String
    var icon: String
    var kind: PaletteKind
    var target: String
}

// MARK: - Rail panes

/// Selections shared by the context sidebar's rail and each tab's detail.
enum LearningPane: Hashable, Sendable {
    case chats
    case data
    case reflections
    case lesson(UUID)
}

enum WorkflowPane: Hashable, Sendable {
    case intake
    case pipeline(UUID)
}

enum ToolPane: Hashable, Sendable {
    case tool(String)
    case skill(String)
    case server(String)
}

enum MemoryPane: Hashable, Sendable {
    case profile
    case pattern(Int)
}

// MARK: - App state

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    // shell
    var tab: TopDockTab = .home {
        didSet { pushHistory(tab) }
    }
    var sidebarVisible = true
    var themeMode: ThemeMode = .dark
    var paletteOpen = false
    var logsOpen = false
    var configOpen = false
    var mcpAddOpen = false
    var selectedArtifact: ArtifactItem?

    // runtime
    var runtime: RuntimeMode = .probing
    var endpoint = "127.0.0.1:8000"
    var workspaceLabel = UserDefaults.standard.string(forKey: "april.workspace") ?? "APRIL_AGENT" {
        didSet { UserDefaults.standard.set(workspaceLabel, forKey: "april.workspace") }
    }
    var sessionID = "default"
    /// `default` sends no reasoning field; everything else is a level the
    /// configured model actually advertises (`/api/intelligence`).
    var thinkLevel = UserDefaults.standard.string(forKey: "april.thinkLevel") ?? "default" {
        didSet { UserDefaults.standard.set(thinkLevel, forKey: "april.thinkLevel") }
    }
    var intelligenceModes: [String] = ["default", "low", "medium", "high"]
    var thinkEnabled: Bool { thinkLevel != "default" }

    /// Keep the stored level only if this model offers it; otherwise Default.
    func applyIntelligence(_ modes: [String]) {
        let list = modes.isEmpty ? ["default"] : modes
        intelligenceModes = list
        if !list.contains(thinkLevel) { thinkLevel = "default" }
    }

    /// What `/api/chat` sends: `null` = provider default, bool for on/off
    /// models, a level string for models that enumerate efforts.
    var thinkPayload: Any {
        switch thinkLevel {
        case "default": return NSNull()
        case "off": return false
        case "on": return true
        default: return thinkLevel
        }
    }

    var passiveLearning = UserDefaults.standard.bool(forKey: "april.passiveLearning") {
        didSet { UserDefaults.standard.set(passiveLearning, forKey: "april.passiveLearning") }
    }
    var lastError: String?
    var usage = UsageInfo.zero

    // conversation
    var sessions: [ChatSession] = []

    /// Only sessions with at least one stored turn belong in history; a new
    /// window is just an active id until its first message is sent.
    var savedSessions: [ChatSession] {
        sessions.filter { $0.messageCount > 0 }
    }

    var activeSessionID: String?
    var messages: [ChatMessage] = []
    var draft = ""
    var attachments: [Attachment] = []
    var isStreaming = false
    var queuedPrompt: String?
    var pinned: Set<String> = []
    var unread: Set<String> = []
    var archived: Set<String> = []

    // rail selections: the context sidebar and each tab's detail share these
    var bodyPane: String?
    var learningPane: LearningPane? = .chats
    var workflowPane: WorkflowPane?
    var toolPane: ToolPane?
    var memoryPane: MemoryPane? = .profile
    var codePane = "firmware/node_arm/main.cpp"

    // data
    var devices: [ESP32DeviceNode] = []
    /// True when the runtime mounts the file-backed limb registry (add/remove).
    var limbsWired = false
    /// USB ttys the backend detected (`/dev/cu.usbmodem*` and friends).
    var serialPorts: [String] = []
    var deviceEvents: [RunEvent] = []
    /// Every runtime event, oldest first; the live-log sidebar renders this.
    var logs: [RunEvent] = []
    var lessons: [LessonItem] = []
    var workflows: [AIWorkflow] = []
    var patterns: [MemoryPattern] = []
    var llm = LLMSettings.empty
    var learnTargets: [String] = []
    var mcpServers: [MCPServerItem] = []
    var tools: [ToolItem] = []
    var skills: [SkillItem] = []
    var ocean = MockData.aprilOcean
    var profiles: [OceanProfile] = MockData.profiles
    var files: [WorkspaceFile] = MockData.workspaceTree
    var diffs: [DiffFile] = MockData.diffs
    var codeComments: [String: [String]] = [:]

    // internal
    let client = AprilRuntimeClient()
    private var demoTranscripts: [String: [ChatMessage]] = [:]
    private var streamTask: Task<Void, Never>?
    private var hasBooted = false
    private var history: [TopDockTab] = [.home]
    private var historyIndex = 0
    private var pushingHistory = false
    /// Titles renamed locally; the runtime has no rename route, so these live in
    /// UserDefaults and are re-applied whenever the session list is reloaded.
    private var titleOverrides: [String: String] = [:]

    private init() {
        themeMode = ThemeMode(
            rawValue: UserDefaults.standard.string(forKey: "april.theme") ?? ""
        ) ?? .dark
        pinned = Self.loadSet("april.pinned")
        unread = Self.loadSet("april.unread")
        archived = Self.loadSet("april.archived")
        titleOverrides = UserDefaults.standard.dictionary(forKey: "april.titles") as? [String: String] ?? [:]
        applyTheme()
    }

    // MARK: Boot

    func boot() async {
        guard !hasBooted else { return }
        hasBooted = true
        if await client.probe() {
            runtime = .live
            await loadLive()
        } else {
            runtime = .demo
            loadDemo()
        }
    }

    func reconnect() async {
        runtime = .probing
        client.stopEventStream()
        if await client.probe() {
            runtime = .live
            await loadLive()
        } else {
            runtime = .demo
            loadDemo()
            lastError = "No runtime on \(endpoint). Showing demo data; start the API with the command in Settings."
        }
    }

    func saveLLM(provider: String, baseURL: String, model: String, apiKey: String) async -> String? {
        guard runtime.isLive else { return "Start the Python runtime first." }
        do {
            llm = try await client.updateLLMSettings(
                provider: provider, baseURL: baseURL, model: model, apiKey: apiKey
            )
            // A model swap swaps its levels too; never hold up the sheet on it.
            Task {
                if let modes = try? await client.fetchIntelligence() { applyIntelligence(modes) }
            }
            return nil
        } catch {
            return "Could not save the provider: \(error.localizedDescription)"
        }
    }

    private func loadLive() async {
        lastError = nil
        devices = []
        deviceEvents = []
        logs = []
        lessons = []
        workflows = []
        files = []
        diffs = []
        learnTargets = []
        do {
            sessions = try await client.fetchSessions().map { row in
                ChatSession(
                    id: row.id,
                    title: row.title ?? "Session \(row.id.prefix(8))",
                    date: row.date,
                    messageCount: row.messageCount,
                    pinned: row.pinned,
                    archived: row.archived
                )
            }
            let current = try await client.fetchCurrentSession()
            sessionID = current.id
            activeSessionID = current.id
            messages = current.messages
            usage = try await client.fetchUsage()
            tools = try await client.fetchTools()
            skills = try await client.fetchSkills().skills
            let mcp = try await client.fetchMCP()
            mcpServers = mcp
            patterns = try await client.fetchPatterns()
            llm = (try? await client.fetchLLMSettings()) ?? .empty
            if let learning = try? await client.fetchLearningSettings() {
                passiveLearning = learning.passiveLearning
            }
            client.startEventStream { [weak self] message in
                self?.handleRuntimeEvent(message)
            }
        } catch {
            lastError = "Runtime connected, but a route failed: \(error.localizedDescription)"
        }
        await refreshLimbs()
        // Provider metadata, not the boot path: a dead or slow endpoint costs
        // the first paint nothing.
        Task {
            if let modes = try? await client.fetchIntelligence() {
                applyIntelligence(modes)
            }
        }
    }

    private func loadDemo() {
        sessions = MockData.sessions.map { session in
            var copy = session
            copy.pinned = pinned.contains(session.id)
            copy.archived = archived.contains(session.id)
            if let renamed = titleOverrides[session.id] { copy.title = renamed }
            return copy
        }
        demoTranscripts = MockData.transcripts
        activeSessionID = sessions.first?.id
        messages = demoTranscripts[activeSessionID ?? ""] ?? []
        sessionID = activeSessionID ?? "demo"
        devices = MockData.devices
        deviceEvents = MockData.deviceEvents
        logs = MockData.deviceEvents
        lessons = MockData.lessons
        workflows = MockData.workflows
        patterns = MockData.patterns
        mcpServers = MockData.mcpServers
        tools = MockData.tools
        skills = MockData.skills
        ocean = MockData.aprilOcean
        files = MockData.workspaceTree
        diffs = MockData.diffs
        learnTargets = ["memory", "device"]
        usage = UsageInfo(prompt: 18420, completion: 6210, total: 24630, calls: 14, cost: 0.0)
    }

    // MARK: Body (limb registry)

    func refreshLimbs() async {
        guard runtime.isLive else { return }
        do {
            let envelope = try await client.fetchLimbs()
            limbsWired = envelope.registry
            serialPorts = envelope.ports ?? []
            devices = envelope.devices.map { Self.node($0) }
        } catch {
            limbsWired = false
            lastError = "Could not read the body: \(error.localizedDescription)"
        }
    }

    func probeLimb(id: String) async {
        guard runtime.isLive else { return }
        do {
            let probe = try await client.probeLimb(id: id)
            update(id: id) { node in
                node.checked = true
                node.online = probe.ok
                node.error = probe.ok ? nil : (probe.error.isEmpty ? "unreachable" : probe.error)
                node.telemetry = Self.prettyJSON(probe.summary)
                node.metrics = Self.parseMetrics(probe.summary)
            }
        } catch {
            update(id: id) { node in
                node.checked = true
                node.online = false
                node.error = error.localizedDescription
            }
        }
    }

    func probeAllLimbs() async {
        for node in devices {
            await probeLimb(id: node.id)
        }
    }

    func registerLimb(name: String, transport: String, address: String) async -> String? {
        guard runtime.isLive else { return "Start the Python runtime to register a limb." }
        do {
            _ = try await client.createLimb(name: name, transport: transport, address: address)
            await refreshLimbs()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func removeLimb(id: String) async -> String? {
        guard runtime.isLive else { return "Start the Python runtime to remove a limb." }
        do {
            try await client.deleteLimb(id: id)
            await refreshLimbs()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func update(id: String, _ body: (inout ESP32DeviceNode) -> Void) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        body(&devices[index])
    }

    private static func node(_ record: LimbRecord) -> ESP32DeviceNode {
        ESP32DeviceNode(
            id: record.id,
            name: record.name,
            kind: record.kind,
            risk: record.risk,
            online: false,
            address: record.address,
            metrics: [],
            sparkline: [],
            framePreview: nil,
            checked: false,
            source: record.source,
            removable: record.removable
        )
    }

    private static func parseMetrics(_ summary: String) -> [DeviceMetric] {
        guard
            let data = summary.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        var out: [DeviceMetric] = []
        if let pins = object["pins"] as? [Any] {
            out.append(DeviceMetric(label: "pins", value: "\(pins.count)", icon: "cpu"))
        }
        if let heap = object["heap"] as? Int {
            out.append(DeviceMetric(label: "heap", value: "\(heap / 1024)k", icon: "memorychip"))
        }
        if let rssi = object["rssi"] as? Int {
            out.append(DeviceMetric(label: "rssi", value: "\(rssi) dBm", icon: "wifi"))
        } else if let uptime = object["uptime_ms"] as? Int {
            out.append(DeviceMetric(label: "uptime", value: "\(uptime / 1000)s", icon: "clock"))
        }
        return Array(out.prefix(3))
    }

    private static func prettyJSON(_ summary: String) -> String {
        guard
            !summary.isEmpty,
            let data = summary.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data),
            let pretty = try? JSONSerialization.data(
                withJSONObject: object, options: [.prettyPrinted, .sortedKeys]
            ),
            let text = String(data: pretty, encoding: .utf8)
        else { return summary }
        return text
    }

    // MARK: Sessions

    func newSession() async {
        if runtime.isLive {
            do {
                let id = try await client.newSession()
                sessionID = id
                activeSessionID = id
                messages = []
                sessions = try await client.fetchSessions().map {
                    ChatSession(id: $0.id, title: $0.title ?? "Session \($0.id.prefix(8))", date: $0.date, messageCount: $0.messageCount, pinned: $0.pinned, archived: $0.archived)
                }
            } catch {
                lastError = "Could not create a session: \(error.localizedDescription)"
            }
            return
        }
        let id = "local-\(UUID().uuidString.prefix(6))"
        demoTranscripts[id] = []
        activeSessionID = id
        sessionID = id
        messages = []
        // No history row until the first message; `submit` inserts it.
    }

    func restoreSession(_ session: ChatSession) async {
        if activeSessionID == session.id { return }
        unread.remove(session.id)
        Self.saveSet(unread, "april.unread")
        if runtime.isLive {
            do {
                try await client.restore(id: session.id)
                let current = try await client.fetchSession(id: session.id)
                sessionID = session.id
                activeSessionID = session.id
                messages = current.messages
                usage = try await client.fetchUsage()
            } catch {
                lastError = "Could not restore \(session.id): \(error.localizedDescription)"
            }
            return
        }
        if let active = activeSessionID {
            demoTranscripts[active] = messages
        }
        activeSessionID = session.id
        sessionID = session.id
        messages = demoTranscripts[session.id] ?? []
    }

    /// Live mode writes through to the runtime; demo mode keeps its local view.
    private func persist(
        _ session: ChatSession,
        title: String? = nil,
        pinned: Bool? = nil,
        archived: Bool? = nil
    ) async -> Bool {
        guard runtime.isLive else { return true }
        do {
            try await client.updateSession(id: session.id, title: title, pinned: pinned, archived: archived)
            return true
        } catch {
            lastError = "Could not update \(session.id): \(error.localizedDescription)"
            return false
        }
    }

    func togglePin(_ session: ChatSession) async {
        let next = !session.pinned
        guard await persist(session, pinned: next) else { return }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].pinned = next
        }
        if !runtime.isLive {
            if next { pinned.insert(session.id) } else { pinned.remove(session.id) }
            Self.saveSet(pinned, "april.pinned")
        }
    }

    func markUnread(_ session: ChatSession) {
        unread.insert(session.id)
        Self.saveSet(unread, "april.unread")
    }

    func rename(_ session: ChatSession, to title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, await persist(session, title: trimmed) else { return }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].title = trimmed
        }
        if !runtime.isLive {
            titleOverrides[session.id] = trimmed
            UserDefaults.standard.set(titleOverrides, forKey: "april.titles")
        }
    }

    func setArchived(_ session: ChatSession, _ value: Bool) async {
        guard await persist(session, archived: value) else { return }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].archived = value
        }
        if !runtime.isLive {
            if value { archived.insert(session.id) } else { archived.remove(session.id) }
            Self.saveSet(archived, "april.archived")
        }
    }

    /// Deletes the session and its transcript. Structured memories survive.
    func deleteSession(_ session: ChatSession) async {
        if runtime.isLive {
            do {
                try await client.deleteSession(id: session.id)
            } catch {
                lastError = "Could not delete \(session.id): \(error.localizedDescription)"
                return
            }
        }
        sessions.removeAll { $0.id == session.id }
        demoTranscripts[session.id] = nil
        pinned.remove(session.id)
        unread.remove(session.id)
        archived.remove(session.id)
        titleOverrides[session.id] = nil
        Self.saveSet(pinned, "april.pinned")
        Self.saveSet(unread, "april.unread")
        Self.saveSet(archived, "april.archived")
        UserDefaults.standard.set(titleOverrides, forKey: "april.titles")
        if activeSessionID == session.id {
            activeSessionID = nil
            sessionID = "default"
            messages = []
        }
    }

    // MARK: Learning intake

    /// Channel 1: send a selected chat to the learning engine through the judge gate.
    func sendToLearning(_ session: ChatSession) async {
        guard runtime.isLive else {
            lastError = "Learning intake needs the live runtime."
            return
        }
        do {
            let decision = try await client.sendToLearning(sessionID: session.id)
            logs.append(
                RunEvent(
                    type: "intake",
                    message: decision.admitted
                        ? "learning: admitted “\(session.title)” → targets: \(decision.lessons.joined(separator: ", "))"
                        : "learning: rejected “\(session.title)” — \(decision.reason)"
                )
            )
            if logs.count > 200 { logs.removeFirst(logs.count - 200) }
        } catch {
            lastError = "Could not send \(session.id) to learning: \(error.localizedDescription)"
        }
    }

    /// Channel 2: data in any format → model-authors a workflow → engine pass.
    /// Returns nil on success or the rejection/error reason.
    func learnWorkflow(from data: String, title: String) async -> String? {
        guard runtime.isLive else { return "Learning intake needs the live runtime." }
        do {
            let result = try await client.learnFromData(data: data, title: title)
            logs.append(
                RunEvent(
                    type: "intake",
                    message: result.admitted
                        ? "learning: workflow authored → \(result.path)"
                        : "learning: rejected — \(result.reason)"
                )
            )
            if logs.count > 200 { logs.removeFirst(logs.count - 200) }
            return result.admitted ? nil : result.reason
        } catch {
            return error.localizedDescription
        }
    }

    /// Channel 3: captured thinking traces → judge → learn targets.
    /// Returns a short status line for the Learning tab.
    func learnFromReflections() async -> String? {
        guard runtime.isLive else { return "Learning intake needs the live runtime." }
        do {
            let records = try await client.learnFromReflections(limit: 5)
            if records.isEmpty { return "No reflections captured yet." }
            let admitted = records.filter(\.admitted).count
            logs.append(
                RunEvent(
                    type: "intake",
                    message: "learning: reflections \(admitted)/\(records.count) admitted"
                )
            )
            if logs.count > 200 { logs.removeFirst(logs.count - 200) }
            return "\(admitted) of \(records.count) admitted."
        } catch {
            return error.localizedDescription
        }
    }

    /// The passive-learning toggle: when on, admitted turns learn in the background.
    /// Local state sets synchronously; the runtime write-through is async behind it.
    func setPassiveLearning(_ value: Bool) {
        passiveLearning = value
        guard runtime.isLive else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let saved = try await self.client.updateLearningSettings(passive: value)
                self.passiveLearning = saved.passiveLearning
            } catch {
                self.lastError =
                    "Could not save the learning toggle: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Sending

    func submit(_ raw: String? = nil) {
        let text = (raw ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if isStreaming {
            queuedPrompt = text
            if raw == nil { draft = "" }
            return
        }
        if raw == nil { draft = "" }
        if handleSlash(text) { return }

        let attached = attachments
        attachments = []
        var outgoing = text
        if !attached.isEmpty {
            outgoing += "\n\nAttached context:\n" + attached.map { "- \($0.kind == .device ? "device" : "file"): \($0.path)" }.joined(separator: "\n")
        }

        // Make sure the active chat shows up in history as soon as a message is
        // sent — including the default chat window, which only becomes a real
        // session row on the backend once a turn is remembered.
        if activeSessionID == nil { activeSessionID = sessionID }
        if let id = activeSessionID, !sessions.contains(where: { $0.id == id }) {
            sessions.insert(ChatSession(id: id, title: "New session", date: Date()), at: 0)
        }

        var user = ChatMessage(role: .user, text: text)
        user.attachments = attached
        messages.append(user)
        updateSessionMeta()

        var assistant = ChatMessage(role: .assistant, text: "")
        assistant.isStreaming = true
        // Seed the trace so even an instant or event-less reply keeps an
        // inspectable "Worked for …" disclosure once it completes.
        assistant.steps = [TurnStep(title: "Sending to the runtime")]
        messages.append(assistant)
        let assistantID = assistant.id
        isStreaming = true

        streamTask = Task { [weak self] in
            guard let self else { return }
            let stream = self.runtime.isLive
                ? self.client.chat(prompt: outgoing, sessionID: self.sessionID, think: self.thinkPayload)
                : self.client.demoChat(prompt: text)
            var finalText = ""
            for await event in stream {
                if Task.isCancelled { break }
                switch event {
                case .started:
                    self.updateMessage(assistantID) { $0.phase = "Sending to the runtime" }
                case .phase(let text):
                    self.updateMessage(assistantID) { message in
                        message.phase = text
                        if message.steps.last?.title != text {
                            message.steps.append(TurnStep(title: text))
                        }
                    }
                case .delta(let chunk):
                    finalText += chunk
                    self.updateMessage(assistantID) { $0.text = finalText }
                case .activity(let activity):
                    self.updateMessage(assistantID) { $0.activities.append(activity) }
                case .activityUpdate(let id, let status, let result):
                    self.updateMessage(assistantID) { message in
                        guard let index = message.activities.firstIndex(where: { $0.id == id }) else { return }
                        message.activities[index].status = status
                        message.activities[index].result = result
                        message.activities[index].duration = Date().timeIntervalSince(
                            message.activities[index].startedAt
                        )
                    }
                case .blocked(let block):
                    self.updateMessage(assistantID) { $0.blocked = block }
                case .artifact(let artifact):
                    self.updateMessage(assistantID) { $0.artifacts.append(artifact) }
                case .done(let full):
                    self.updateMessage(assistantID) {
                        $0.text = full.isEmpty ? finalText : full
                        self.closeTrace(&$0, title: "Replied")
                        $0.isStreaming = false
                        $0.phase = ""
                    }
                case .failed(let message):
                    self.updateMessage(assistantID) {
                        $0.text = $0.text.isEmpty ? "The runtime returned an error." : $0.text
                        self.closeTrace(&$0, title: "Failed", detail: message)
                        $0.isStreaming = false
                        $0.phase = ""
                        $0.activities.append(
                            ToolActivity(name: "error", summary: message, status: .failed, result: message)
                        )
                    }
                }
            }
            if Task.isCancelled {
                self.updateMessage(assistantID) {
                    self.closeTrace(&$0, title: "Stopped")
                    $0.isStreaming = false
                    $0.interrupted = true
                    $0.phase = ""
                }
            }
            self.finishTurn()
        }
    }

    /// One terminal step per turn, so a completed reply always exposes its
    /// trace after streaming stops.
    private func closeTrace(_ message: inout ChatMessage, title: String, detail: String = "") {
        if message.steps.last?.title != title {
            message.steps.append(TurnStep(title: title, detail: detail))
        }
    }

    private func finishTurn() {
        isStreaming = false
        updateSessionMeta()
        if runtime.isLive {
            Task { [weak self] in
                guard let self else { return }
                if let fresh = try? await self.client.fetchUsage() {
                    self.usage = fresh
                }
                if let rows = try? await self.client.fetchSessions() {
                    self.sessions = rows.map {
                        ChatSession(
                            id: $0.id,
                            title: $0.title ?? "Session \\($0.id.prefix(8))",
                            date: $0.date,
                            messageCount: $0.messageCount,
                            pinned: $0.pinned,
                            archived: $0.archived
                        )
                    }
                }
            }
        }
        if let queued = queuedPrompt {
            queuedPrompt = nil
            submit(queued)
        }
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        if let last = messages.indices.last, messages[last].role == .assistant {
            messages[last].isStreaming = false
            messages[last].interrupted = true
        }
    }

    func cancelQueued() {
        queuedPrompt = nil
    }

    func editQueued(_ text: String) {
        draft = text
        queuedPrompt = nil
    }

    func retry(assistantID: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == assistantID }) else { return }
        let prior = messages[..<index].last(where: { $0.role == .user })
        guard let text = prior?.text else { return }
        submit(text)
    }

    func approveBlocked(_ block: BlockInfo, messageID: UUID) {
        guard block.recoverable else { return }
        let prompt = "\(block.command)  # user approved"
        updateMessage(messageID) { $0.blocked = nil }
        submit(prompt)
    }

    func dismissBlocked(messageID: UUID) {
        updateMessage(messageID) { $0.blocked = nil }
    }

    // MARK: Slash commands

    private func handleSlash(_ text: String) -> Bool {
        guard text.hasPrefix("/") else { return false }
        let command = text.split(separator: " ").first.map(String.init) ?? text
        switch command {
        case "/new", "/clear":
            Task { await newSession() }
        case "/home": tab = .home
        case "/body": tab = .body
        case "/learning": tab = .learning
        case "/workflows": tab = .workflows
        case "/mcp", "/tools": tab = .tools
        case "/memory", "/persona": tab = .memory
        case "/code": tab = .code
        case "/help":
            messages.append(ChatMessage(role: .assistant, text: MockData.slashHelp))
        default:
            return false
        }
        return true
    }

    // MARK: Runtime events (live)

    private func handleRuntimeEvent(_ message: SSEMessage) {
        guard
            let data = message.data.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        let type = object["type"] as? String ?? message.event
        let payload = object["payload"] as? [String: Any] ?? [:]

        switch type {
        case "tool_call.start":
            let name = payload["tool_name"] as? String ?? "tool"
            let callID = payload["tool_call_id"] as? String ?? UUID().uuidString
            let args = payload["tool_args"].flatMap { Self.summary($0) } ?? ""
            let activity = ToolActivity(id: UUID(), name: name, summary: args)
            appendActivity(activity, callID: callID)
            recordPhase("Running \(name)", detail: args)
        case "tool_call.done":
            let callID = payload["tool_call_id"] as? String ?? ""
            let success = payload["success"] as? Bool ?? false
            let result = payload["result"] as? String ?? ""
            completeActivity(callID: callID, success: success, result: result)
            let name = payload["tool_name"] as? String ?? "tool"
            recordPhase(
                success ? "\(name) returned" : "\(name) failed",
                detail: String(result.prefix(160))
            )
        case "status":
            let status = payload["status"] as? String ?? "status"
            deviceEvents.append(RunEvent(type: "status", message: status))
            recordPhase(TurnPhase.text(payload))
        case "error":
            let text = payload["message"] as? String ?? "runtime error"
            lastError = text
            appendActivity(
                ToolActivity(name: "error", summary: text, status: .failed, result: text),
                callID: UUID().uuidString
            )
        case "telemetry":
            let text = payload["message"] as? String ?? Self.summary(payload)
            deviceEvents.append(RunEvent(type: "telemetry", message: text))
            if deviceEvents.count > 120 { deviceEvents.removeFirst(deviceEvents.count - 120) }
        default:
            break
        }

        guard type != "message.delta" else { return }
        let summary: String
        switch type {
        case "tool_call.start":
            let name = payload["tool_name"] as? String ?? "tool"
            let args = payload["tool_args"].flatMap { Self.summary($0) } ?? ""
            summary = args.isEmpty ? name : "\(name) \(args)"
        case "tool_call.done":
            let name = payload["tool_name"] as? String ?? "tool"
            let ok = payload["success"] as? Bool ?? false
            let result = payload["result"] as? String ?? ""
            summary = "\(ok ? "ok" : "failed") · \(name) · \(result.prefix(120))"
        case "tool_call.output":
            summary = (payload["text"] as? String) ?? Self.summary(payload)
        case "message.done":
            summary = (payload["full_content"] as? String).map { String($0.prefix(120)) } ?? "reply"
        case "log":
            summary = "\(payload["level"] as? String ?? "log") · \(payload["message"] as? String ?? "")"
        default:
            summary = (payload["message"] as? String)
                ?? (payload["status"] as? String)
                ?? Self.summary(payload)
        }
        logs.append(RunEvent(type: type, message: summary))
        if logs.count > 200 { logs.removeFirst(logs.count - 200) }
    }

    private func recordPhase(_ title: String, detail: String = "") {
        guard let index = activeAssistantIndex() else { return }
        messages[index].phase = title
        if messages[index].steps.last?.title != title {
            messages[index].steps.append(TurnStep(title: title, detail: detail))
        }
    }

    private func appendActivity(_ activity: ToolActivity, callID: String) {        guard let index = activeAssistantIndex() else { return }
        var copy = activity
        copy.id = UUID()
        messages[index].activities.append(copy)
        activityCallIDs[copy.id] = callID
    }

    private func completeActivity(callID: String, success: Bool, result: String) {
        guard let index = activeAssistantIndex() else { return }
        guard let activityIndex = messages[index].activities.firstIndex(where: {
            activityCallIDs[$0.id] == callID
        }) else { return }
        messages[index].activities[activityIndex].status = success ? .ok : .failed
        messages[index].activities[activityIndex].result = result
        messages[index].activities[activityIndex].duration = Date().timeIntervalSince(
            messages[index].activities[activityIndex].startedAt
        )
    }

    private var activityCallIDs: [UUID: String] = [:]

    private func activeAssistantIndex() -> Int? {
        if isStreaming, let last = messages.indices.last, messages[last].role == .assistant {
            return last
        }
        return messages.indices.last(where: { messages[$0].role == .assistant })
    }

    // MARK: Attachments & panels

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        if panel.runModal() == .OK {
            for url in panel.urls {
                attachments.append(
                    Attachment(
                        name: url.lastPathComponent,
                        kind: url.pathExtension.lowercased() == "png" || url.pathExtension.lowercased() == "jpg" ? .image : .file,
                        path: url.path
                    )
                )
            }
        }
    }

    func attachDevice(_ device: ESP32DeviceNode) {
        attachments.append(
            Attachment(name: device.name, kind: .device, path: device.address.isEmpty ? device.id : device.address)
        )
    }

    func attachWorkflow(_ workflow: AIWorkflow) {
        attachments.append(Attachment(name: workflow.name, kind: .workflow, path: workflow.mode))
    }

    func removeAttachment(_ attachment: Attachment) {
        attachments.removeAll { $0.id == attachment.id }
    }

    func pickWorkspace() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Use workspace"
        if panel.runModal() == .OK, let url = panel.url {
            workspaceLabel = url.lastPathComponent
        }
    }

    func removeWorkspace() {
        workspaceLabel = ""
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func setTheme(_ mode: ThemeMode) {
        themeMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "april.theme")
        applyTheme()
    }

    private func applyTheme() {
        NSApp?.appearance = NSAppearance(named: themeMode == .dark ? .darkAqua : .aqua)
    }

    // MARK: Tabs

    func select(_ tab: TopDockTab) {
        if self.tab == tab { return }
        self.tab = tab
    }

    func goBack() {
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        pushingHistory = true
        tab = history[historyIndex]
        pushingHistory = false
    }

    func goForward() {
        guard historyIndex < history.count - 1 else { return }
        historyIndex += 1
        pushingHistory = true
        tab = history[historyIndex]
        pushingHistory = false
    }

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }

    private func pushHistory(_ tab: TopDockTab) {
        guard !pushingHistory else { return }
        if history[historyIndex] == tab { return }
        history = Array(history.prefix(historyIndex + 1))
        history.append(tab)
        historyIndex = history.count - 1
    }

    // MARK: Palette

    var paletteItems: [PaletteItem] {
        var items: [PaletteItem] = []

        for tab in TopDockTab.allCases {
            items.append(
                PaletteItem(
                    id: "tab-\(tab.rawValue)",
                    title: tab.title,
                    subtitle: "Top dock · ⌘\(tab.shortcut)",
                    icon: tab.icon,
                    kind: .tab,
                    target: tab.rawValue
                )
            )
        }
        for session in savedSessions {
            items.append(
                PaletteItem(
                    id: "session-\(session.id)",
                    title: session.title,
                    subtitle: "\(session.messageCount) messages · session",
                    icon: "bubble.left.and.bubble.right",
                    kind: .session,
                    target: session.id
                )
            )
        }
        for device in devices {
            items.append(
                PaletteItem(
                    id: "device-\(device.id)",
                    title: device.name,
                    subtitle: "\(device.kind) · risk \(device.risk) · \(device.online ? "online" : "offline")",
                    icon: "cpu",
                    kind: .device,
                    target: device.id
                )
            )
        }
        for lesson in lessons {
            items.append(
                PaletteItem(
                    id: "lesson-\(lesson.id)",
                    title: lesson.cue,
                    subtitle: "\(lesson.target) · score \(String(format: "%.2f", lesson.score))",
                    icon: "graduationcap",
                    kind: .lesson,
                    target: lesson.cue
                )
            )
        }
        for workflow in workflows {
            items.append(
                PaletteItem(
                    id: "workflow-\(workflow.id)",
                    title: workflow.name,
                    subtitle: "\(workflow.mode) · \(workflow.steps.count) steps",
                    icon: "arrow.triangle.branch",
                    kind: .workflow,
                    target: workflow.name
                )
            )
        }
        for tool in tools {
            items.append(
                PaletteItem(
                    id: "tool-\(tool.name)",
                    title: tool.name,
                    subtitle: "builtin tool",
                    icon: "wrench.and.screwdriver",
                    kind: .tool,
                    target: tool.name
                )
            )
        }
        for skill in skills {
            items.append(
                PaletteItem(
                    id: "skill-\(skill.name)",
                    title: skill.name,
                    subtitle: "skill · \(skill.scope)",
                    icon: "book.closed",
                    kind: .skill,
                    target: skill.name
                )
            )
        }
        for diff in diffs {
            items.append(
                PaletteItem(
                    id: "file-\(diff.path)",
                    title: diff.path,
                    subtitle: "+\(diff.additions) −\(diff.deletions)",
                    icon: "doc.text",
                    kind: .file,
                    target: diff.path
                )
            )
        }
        return items
    }

    func activate(_ item: PaletteItem) {
        switch item.kind {
        case .tab:
            if let tab = TopDockTab(rawValue: item.target) { select(tab) }
        case .session:
            if let session = sessions.first(where: { $0.id == item.target }) {
                Task { await restoreSession(session) }
            }
        case .device:
            bodyPane = item.target
            select(.body)
        case .lesson:
            if let lesson = lessons.first(where: { $0.cue == item.target }) {
                learningPane = .lesson(lesson.id)
            }
            select(.learning)
        case .workflow:
            if let workflow = workflows.first(where: { $0.name == item.target }) {
                workflowPane = .pipeline(workflow.id)
            }
            select(.workflows)
        case .tool:
            toolPane = .tool(item.target)
            select(.tools)
        case .skill:
            toolPane = .skill(item.target)
            select(.tools)
        case .file:
            codePane = item.target
            select(.code)
        }
        paletteOpen = false
    }

    // MARK: Helpers

    private func updateMessage(_ id: UUID, _ body: (inout ChatMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        body(&messages[index])
    }

    private func updateSessionMeta() {
        guard let id = activeSessionID, let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].messageCount = messages.count
        if sessions[index].title.hasPrefix("New session")
            || sessions[index].title.hasPrefix("Local")
            || sessions[index].title.hasPrefix("Session ") {
            if let firstUser = messages.first(where: { $0.role == .user })?.text {
                sessions[index].title = String(firstUser.prefix(42))
            }
        }
        if !runtime.isLive {
            demoTranscripts[id] = messages
        }
    }

    private static func summary(_ value: Any) -> String {
        if let string = value as? String { return string }
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return String(describing: value)
    }

    private static func loadSet(_ key: String) -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: key),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(ids)
    }

    private static func saveSet(_ ids: Set<String>, _ key: String) {
        guard let data = try? JSONEncoder().encode(Array(ids).sorted()) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
