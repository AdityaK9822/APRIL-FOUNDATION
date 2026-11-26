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

    var label: String {
        switch self {
        case .probing: "Connecting…"
        case .live: "127.0.0.1:8000"
        case .demo: "Offline · Demo"
        }
    }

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
    var reasoning: ReasoningSummary?
    var attachments: [Attachment] = []
    var isStreaming = false
    var interrupted = false
}

struct ChatSession: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var date: Date
    var messageCount: Int = 0
    var pinned: Bool = false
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

struct ReasoningSummary: Sendable {
    var seconds: Double
    var candidates: Int
    var stages: [String]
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
    var showLiveDevices = true
    var themeMode: ThemeMode = .dark
    var paletteOpen = false
    var inspectorOpen = false
    var configOpen = false
    var mcpAddOpen = false
    var selectedArtifact: ArtifactItem?

    // runtime
    var runtime: RuntimeMode = .probing
    var endpoint = "127.0.0.1:8000"
    var workspaceLabel = "APRIL_AGENT"
    var sessionID = "default"
    var lastError: String?
    var usage = UsageInfo.zero

    // conversation
    var sessions: [ChatSession] = []
    var activeSessionID: String?
    var messages: [ChatMessage] = []
    var draft = ""
    var attachments: [Attachment] = []
    var isStreaming = false
    var queuedPrompt: String?
    var pinned: Set<String> = []

    // data
    var devices: [ESP32DeviceNode] = []
    var deviceEvents: [RunEvent] = []
    var lessons: [LessonItem] = []
    var workflows: [AIWorkflow] = []
    var patterns: [MemoryPattern] = []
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

    private init() {
        themeMode = ThemeMode(
            rawValue: UserDefaults.standard.string(forKey: "april.theme") ?? ""
        ) ?? .dark
        pinned = Self.loadPinned()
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

    private func loadLive() async {
        lastError = nil
        devices = []
        deviceEvents = []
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
                    pinned: pinned.contains(row.id)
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
            client.startEventStream { [weak self] message in
                self?.handleRuntimeEvent(message)
            }
        } catch {
            lastError = "Runtime connected, but a route failed: \(error.localizedDescription)"
        }
    }

    private func loadDemo() {
        sessions = MockData.sessions.map { session in
            var copy = session
            copy.pinned = pinned.contains(session.id)
            return copy
        }
        demoTranscripts = MockData.transcripts
        activeSessionID = sessions.first?.id
        messages = demoTranscripts[activeSessionID ?? ""] ?? []
        sessionID = activeSessionID ?? "demo"
        devices = MockData.devices
        deviceEvents = MockData.deviceEvents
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

    // MARK: Sessions

    func newSession() async {
        if runtime.isLive {
            do {
                let id = try await client.newSession()
                sessionID = id
                activeSessionID = id
                messages = []
                sessions = try await client.fetchSessions().map {
                    ChatSession(id: $0.id, title: $0.title ?? "Session \($0.id.prefix(8))", date: $0.date, messageCount: $0.messageCount, pinned: pinned.contains($0.id))
                }
            } catch {
                lastError = "Could not create a session: \(error.localizedDescription)"
            }
            return
        }
        let id = "local-\(UUID().uuidString.prefix(6))"
        let session = ChatSession(id: id, title: "New session", date: Date())
        sessions.insert(session, at: 0)
        demoTranscripts[id] = []
        activeSessionID = id
        sessionID = id
        messages = []
    }

    func restoreSession(_ session: ChatSession) async {
        if activeSessionID == session.id { return }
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

    func togglePin(_ session: ChatSession) {
        if pinned.contains(session.id) {
            pinned.remove(session.id)
        } else {
            pinned.insert(session.id)
        }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].pinned = pinned.contains(session.id)
        }
        Self.savePinned(pinned)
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

        var user = ChatMessage(role: .user, text: text)
        user.attachments = attached
        messages.append(user)
        updateSessionMeta()

        var assistant = ChatMessage(role: .assistant, text: "")
        assistant.isStreaming = true
        messages.append(assistant)
        let assistantID = assistant.id
        isStreaming = true

        streamTask = Task { [weak self] in
            guard let self else { return }
            let stream = self.runtime.isLive
                ? self.client.chat(prompt: outgoing, sessionID: self.sessionID)
                : self.client.demoChat(prompt: text)
            var finalText = ""
            for await event in stream {
                if Task.isCancelled { break }
                switch event {
                case .started:
                    break
                case .delta(let chunk):
                    finalText += chunk
                    self.updateMessage(assistantID) { $0.text = finalText }
                case .reasoning(let reasoning):
                    self.updateMessage(assistantID) { $0.reasoning = reasoning }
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
                        $0.isStreaming = false
                    }
                case .failed(let message):
                    self.updateMessage(assistantID) {
                        $0.text = $0.text.isEmpty ? "The runtime returned an error." : $0.text
                        $0.isStreaming = false
                        $0.activities.append(
                            ToolActivity(name: "error", summary: message, status: .failed, result: message)
                        )
                    }
                }
            }
            if Task.isCancelled {
                self.updateMessage(assistantID) {
                    $0.isStreaming = false
                    $0.interrupted = true
                }
            }
            self.finishTurn()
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
        case "tool_call.done":
            let callID = payload["tool_call_id"] as? String ?? ""
            let success = payload["success"] as? Bool ?? false
            let result = payload["result"] as? String ?? ""
            completeActivity(callID: callID, success: success, result: result)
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
        case "status":
            let status = payload["status"] as? String ?? "status"
            deviceEvents.append(RunEvent(type: "status", message: status))
        default:
            break
        }
    }

    private func appendActivity(_ activity: ToolActivity, callID: String) {
        guard let index = activeAssistantIndex() else { return }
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
        for session in sessions {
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
            select(.body)
        case .lesson:
            select(.learning)
        case .workflow:
            select(.workflows)
        case .tool, .skill:
            select(.tools)
        case .file:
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
        if sessions[index].title.hasPrefix("New session") || sessions[index].title.hasPrefix("Local") {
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

    private static func loadPinned() -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: "april.pinned"),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(ids)
    }

    private static func savePinned(_ ids: Set<String>) {
        guard let data = try? JSONEncoder().encode(Array(ids).sorted()) else { return }
        UserDefaults.standard.set(data, forKey: "april.pinned")
    }
}
