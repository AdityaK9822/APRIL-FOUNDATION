import Foundation

// MARK: - Transport types

struct SSEMessage {
    var event: String
    var data: String
}

enum ChatStreamEvent {
    case started
    case phase(String)
    case delta(String)
    case activity(ToolActivity)
    case activityUpdate(UUID, ToolStatus, String)
    case blocked(BlockInfo)
    case artifact(ArtifactItem)
    case done(String)
    case failed(String)
}

enum RuntimeClientError: LocalizedError {
    case badURL(String)
    case http(Int, String)
    case offline

    var errorDescription: String? {
        switch self {
        case .badURL(let path): "Bad URL: \(path)"
        case .http(let code, let body): "HTTP \(code): \(body.prefix(240))"
        case .offline: "The local runtime is not reachable."
        }
    }
}

// MARK: - Live payloads

struct LiveSessionRow {
    var id: String
    var date: Date
    var messageCount: Int
    var title: String?
    var pinned: Bool = false
    var archived: Bool = false
}

private struct SessionsEnvelope: Decodable {
    let sessions: [SessionRow]
}

private struct SessionRow: Decodable {
    let id: String
    let created_at: String?
    let last_message_at: String?
    let message_count: Int?
    let title: String?
    let pinned: Bool?
    let archived: Bool?
}

private struct SessionPayload: Decodable {
    let session_id: String
    let messages: [MessageRow]
}

private struct MessageRow: Decodable {
    let role: String
    let content: String
    let created_at: String?
}

private struct SessionCreated: Decodable {
    let session_id: String
}

private struct TokensPayload: Decodable {
    let prompt_tokens: Int?
    let completion_tokens: Int?
    let total_tokens: Int?
    let calls: Int?
    let estimated_cost_usd: Double?
}

private struct ToolsEnvelope: Decodable {
    let tools: [ToolRow]
}

private struct ToolRow: Decodable {
    let name: String
    let description: String?
}

private struct SkillsEnvelope: Decodable {
    let skills: [SkillRow]
    let root: String?
}

private struct SkillRow: Decodable {
    let name: String
    let description: String?
    let scope: String?
}

private struct SkillDetailEnvelope: Decodable {
    let body: String
    let text: String
}

// MARK: Body (limb registry)

struct LimbRecord: Decodable, Sendable {
    let id: String
    let name: String
    let kind: String
    let risk: String
    let address: String
    let source: String
    let removable: Bool
}

struct BodyEnvelope: Decodable, Sendable {
    let devices: [LimbRecord]
    let registry: Bool
    let ports: [String]?
}

struct LimbProbe: Decodable, Sendable {
    let id: String
    let ok: Bool
    let error: String
    let latency_ms: Int
    let summary: String
}

private struct MCPEnvelope: Decodable {
    let servers: [MCPRow]
}

private struct MCPRow: Decodable {
    let id: String?
    let name: String?
    let transport: String?
    let command: String?
    let url: String?
    let enabled: Bool?
}

private struct PatternsEnvelope: Decodable {
    let patterns: [PatternRow]
}

private struct PatternRow: Decodable {
    let id: Int
    let pattern: String
    let tools: [String]?
    let occurrences: Int?
    let status: String?
    let created_at: String?
}

private struct LLMSettingsRow: Decodable {
    let provider: String?
    let base_url: String?
    let model: String?
    let key_set: Bool?

    var settings: LLMSettings {
        LLMSettings(
            provider: provider ?? "openai",
            baseURL: base_url ?? "",
            model: model ?? "",
            keySet: key_set ?? false
        )
    }
}

// MARK: - Live learning payloads

struct LearningSettings: Sendable {
    var passiveLearning = false
    var learnTargets: [String] = []
    var judgeModel = ""
}

struct IntakeDecision: Sendable {
    var sessionID = ""
    var admitted = false
    var reason = ""
    var lessons: [String] = []
}

struct WorkflowIntakeResult: Sendable {
    var admitted = false
    var reason = ""
    var workflow = ""
    var path = ""
}

struct ReflectionIntakeResult: Sendable {
    var id: Int
    var admitted = false
    var reason = ""
    var lessons: [String] = []
}

private struct IntakeEnvelope: Decodable {
    let records: [IntakeRecord]
}

private struct WorkflowIntakeRow: Decodable {
    let admitted: Bool?
    let reason: String?
    let workflow: String?
    let path: String?
}

private struct ReflectionEnvelope: Decodable {
    let records: [ReflectionRow]
}

private struct ReflectionRow: Decodable {
    let id: Int?
    let admitted: Bool?
    let reason: String?
    let lessons: [String]?
}

private struct IntakeRecord: Decodable {
    let session_id: String?
    let admitted: Bool?
    let reason: String?
    let lessons: [String]?

    var decision: IntakeDecision {
        IntakeDecision(
            sessionID: session_id ?? "",
            admitted: admitted ?? false,
            reason: reason ?? "",
            lessons: lessons ?? []
        )
    }
}

private struct LearningSettingsRow: Decodable {
    let passive_learning: Bool?
    let learn_targets: [String]?
    let judge_model: String?
}

// MARK: - Client

/// Talks to the FastAPI front door when it is up; otherwise the caller uses
/// `demoChat`, so the app never blocks on a missing server.
@MainActor
final class AprilRuntimeClient {
    var port: Int = 8000
    private let session: URLSession
    private var eventTask: Task<Void, Never>?
    private let decoder = JSONDecoder()

    init(port: Int = 8000) {
        self.port = port
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 3600
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    var baseURL: String { "http://127.0.0.1:\(port)" }

    // MARK: Health

    func probe() async -> Bool {
        guard let url = URL(string: "\(baseURL)/healthz") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, response) = try await session.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    // MARK: Chat

    func chat(prompt: String, sessionID: String, think: Any) -> AsyncStream<ChatStreamEvent> {
        AsyncStream { continuation in
            let task = Task { @MainActor [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    let body = try JSONSerialization.data(
                        withJSONObject: ["message": prompt, "session_id": sessionID, "think": think]
                    )
                    for try await message in self.sse(path: "/api/chat", method: "POST", body: body) {
                        switch message.event {
                        case "chat.started":
                            continuation.yield(.started)
                        case "message.delta":
                            if let content = Self.string(message.data, key: "content") {
                                continuation.yield(.delta(content))
                            }
                        case "chat.done":
                            break
                        case "error":
                            continuation.yield(.failed(Self.string(message.data, key: "message") ?? "runtime error"))
                        default:
                            break
                        }
                    }
                } catch {
                    if !Task.isCancelled {
                        continuation.yield(.failed(error.localizedDescription))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func startEventStream(_ handler: @escaping @MainActor (SSEMessage) -> Void) {
        stopEventStream()
        eventTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                do {
                    for try await message in self.sse(path: "/api/events") {
                        if Task.isCancelled { break }
                        if message.event == "connected" || message.event == "message.delta" { continue }
                        handler(message)
                    }
                } catch {
                    if Task.isCancelled { break }
                }
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stopEventStream() {
        eventTask?.cancel()
        eventTask = nil
    }

    // MARK: Sessions

    func fetchSessions() async throws -> [LiveSessionRow] {
        let envelope: SessionsEnvelope = try await get("/api/sessions?limit=100&include_archived=true")
        return envelope.sessions.map {
            LiveSessionRow(
                id: $0.id,
                date: Self.date($0.last_message_at ?? $0.created_at),
                messageCount: $0.message_count ?? 0,
                title: $0.title.flatMap { $0.isEmpty ? nil : $0 },
                pinned: $0.pinned ?? false,
                archived: $0.archived ?? false
            )
        }
    }

    func updateSession(id: String, title: String? = nil, pinned: Bool? = nil, archived: Bool? = nil) async throws {
        var body: [String: Any] = [:]
        if let title { body["title"] = title }
        if let pinned { body["pinned"] = pinned }
        if let archived { body["archived"] = archived }
        guard !body.isEmpty else { return }
        let data = try JSONSerialization.data(withJSONObject: body)
        try await request(path: "/api/session/\(id)", method: "PATCH", body: data)
    }

    func deleteSession(id: String) async throws {
        try await request(path: "/api/session/\(id)", method: "DELETE", body: nil)
    }

    func fetchCurrentSession() async throws -> (id: String, messages: [ChatMessage]) {
        let payload: SessionPayload = try await get("/api/session/current")
        return (payload.session_id, Self.messages(payload.messages))
    }

    func fetchSession(id: String) async throws -> (id: String, messages: [ChatMessage]) {
        let payload: SessionPayload = try await get("/api/session/\(id)")
        return (payload.session_id, Self.messages(payload.messages))
    }

    func newSession() async throws -> String {
        let payload: SessionCreated = try await post("/api/sessions/new", json: [:])
        return payload.session_id
    }

    func restore(id: String) async throws {
        // No decode: the body carries a `message_count` int, and a strict
        // `[String: String]` decode here silently broke every session click.
        let data = try JSONSerialization.data(withJSONObject: ["session_id": id])
        try await request(path: "/api/session/restore", method: "POST", body: data)
    }

    // MARK: Learning intake

    func sendToLearning(sessionID: String) async throws -> IntakeDecision {
        let envelope: IntakeEnvelope = try await post(
            "/api/learning/intake/session", json: ["session_ids": [sessionID]]
        )
        return envelope.records.first?.decision ?? IntakeDecision(sessionID: sessionID)
    }

    func learnFromData(data: String, title: String) async throws -> WorkflowIntakeResult {
        let row: WorkflowIntakeRow = try await post(
            "/api/learning/intake/data", json: ["data": data, "title": title]
        )
        return WorkflowIntakeResult(
            admitted: row.admitted ?? false,
            reason: row.reason ?? "",
            workflow: row.workflow ?? "",
            path: row.path ?? ""
        )
    }

    func learnFromReflections(limit: Int) async throws -> [ReflectionIntakeResult] {
        let envelope: ReflectionEnvelope = try await post(
            "/api/learning/intake/reflection", json: ["limit": limit]
        )
        return envelope.records.map {
            ReflectionIntakeResult(
                id: $0.id ?? 0,
                admitted: $0.admitted ?? false,
                reason: $0.reason ?? "",
                lessons: $0.lessons ?? []
            )
        }
    }

    func fetchLearningSettings() async throws -> LearningSettings {
        let row: LearningSettingsRow = try await get("/api/settings/learning")
        return LearningSettings(
            passiveLearning: row.passive_learning ?? false,
            learnTargets: row.learn_targets ?? [],
            judgeModel: row.judge_model ?? ""
        )
    }

    func updateLearningSettings(passive: Bool) async throws -> LearningSettings {
        let data = try JSONSerialization.data(withJSONObject: ["passive_learning": passive])
        let (body, _) = try await request(
            path: "/api/settings/learning", method: "PUT", body: data
        )
        let row: LearningSettingsRow = try decoder.decode(LearningSettingsRow.self, from: body)
        return LearningSettings(
            passiveLearning: row.passive_learning ?? false,
            learnTargets: row.learn_targets ?? [],
            judgeModel: row.judge_model ?? ""
        )
    }

    // MARK: Runtime read-outs

    func fetchUsage() async throws -> UsageInfo {
        let payload: TokensPayload = try await get("/api/tokens")
        return UsageInfo(
            prompt: payload.prompt_tokens ?? 0,
            completion: payload.completion_tokens ?? 0,
            total: payload.total_tokens ?? 0,
            calls: payload.calls ?? 0,
            cost: payload.estimated_cost_usd ?? 0
        )
    }

    func fetchTools() async throws -> [ToolItem] {
        let envelope: ToolsEnvelope = try await get("/api/tools")
        return envelope.tools.map { ToolItem(name: $0.name, description: $0.description ?? "") }
    }

    func fetchSkills() async throws -> (skills: [SkillItem], root: String) {
        let envelope: SkillsEnvelope = try await get("/api/skills")
        let skills = envelope.skills.map {
            SkillItem(name: $0.name, description: $0.description ?? "", scope: $0.scope ?? "")
        }
        return (skills, envelope.root ?? "")
    }

    func fetchSkillText(name: String) async throws -> String {
        let safe = name.addingPercentEncoding(
            withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        ) ?? name
        let envelope: SkillDetailEnvelope = try await get("/api/skills/\(safe)")
        return envelope.body.isEmpty ? envelope.text : envelope.body
    }

    func fetchMCP() async throws -> [MCPServerItem] {
        let envelope: MCPEnvelope = try await get("/api/mcp/servers")
        return envelope.servers.map {
            MCPServerItem(
                id: $0.id ?? ($0.name ?? "server").lowercased(),
                name: $0.name ?? "server",
                transport: $0.transport ?? "stdio",
                command: $0.command ?? "",
                url: $0.url ?? "",
                enabled: $0.enabled ?? true,
                tools: 0
            )
        }
    }

    func createMCP(name: String, transport: String, command: String, url: String) async throws {
        var body: [String: Any] = ["name": name, "transport": transport, "enabled": true]
        if !command.isEmpty { body["command"] = command }
        if !url.isEmpty { body["url"] = url }
        let data = try JSONSerialization.data(withJSONObject: body)
        _ = try await request(path: "/api/mcp/servers", method: "POST", body: data)
    }

    func deleteMCP(id: String) async throws {
        _ = try await request(path: "/api/mcp/servers/\(id)", method: "DELETE", body: nil)
    }

    func testMCP(id: String) async throws -> String {
        let (data, _) = try await request(path: "/api/mcp/servers/\(id)/test", method: "POST", body: nil)
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let reason = object["reason"] as? String, !reason.isEmpty {
            return reason
        }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    // MARK: Body

    func fetchLimbs() async throws -> BodyEnvelope {
        try await get("/api/body")
    }

    func createLimb(
        name: String,
        transport: String,
        address: String,
        risk: String = "low"
    ) async throws -> LimbRecord {
        try await post(
            "/api/body",
            json: ["name": name, "transport": transport, "address": address, "risk": risk]
        )
    }

    func deleteLimb(id: String) async throws {
        _ = try await request(path: "/api/body/\(id)", method: "DELETE", body: nil)
    }

    func probeLimb(id: String) async throws -> LimbProbe {
        let (data, response) = try await request(path: "/api/body/\(id)/test", method: "POST", body: nil)
        try Self.validate(response, data)
        return try decoder.decode(LimbProbe.self, from: data)
    }

    func fetchPatterns() async throws -> [MemoryPattern] {        let envelope: PatternsEnvelope = try await get("/api/patterns?limit=100")
        return envelope.patterns.map {
            MemoryPattern(
                id: $0.id,
                pattern: $0.pattern,
                tools: $0.tools ?? [],
                occurrences: $0.occurrences ?? 1,
                status: $0.status ?? "candidate",
                date: Self.date($0.created_at)
            )
        }
    }

    func setPatternStatus(id: Int, status: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["status": status])
        _ = try await request(path: "/api/patterns/\(id)/status", method: "PATCH", body: body)
    }

    // MARK: LLM provider

    func fetchLLMSettings() async throws -> LLMSettings {
        let row: LLMSettingsRow = try await get("/api/settings/llm")
        return row.settings
    }

    func updateLLMSettings(
        provider: String, baseURL: String, model: String, apiKey: String
    ) async throws -> LLMSettings {
        var payload: [String: Any] = [
            "provider": provider, "base_url": baseURL, "model": model,
        ]
        if !apiKey.isEmpty { payload["api_key"] = apiKey }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await request(path: "/api/settings/llm", method: "PUT", body: body)
        return try decoder.decode(LLMSettingsRow.self, from: data).settings
    }

    func fetchModels() async throws -> [String] {
        let (data, _) = try await request(path: "/api/models", method: "GET", body: nil)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let models = obj["models"] as? [String] { return models }
        return []
    }

    /// The thinking levels this exact model offers — the provider decides.
    func fetchIntelligence() async throws -> [String] {
        let (data, _) = try await request(path: "/api/intelligence", method: "GET", body: nil)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let modes = obj["modes"] as? [String], !modes.isEmpty { return modes }
        return []
    }

    func pullModel(name: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["name": name])
        _ = try await request(path: "/api/models/pull", method: "POST", body: body)
    }

    // MARK: Demo stream

    func demoChat(prompt: String) -> AsyncStream<ChatStreamEvent> {
        AsyncStream { continuation in
            let task = Task { @MainActor in
                let turn = MockData.reply(for: prompt)
                continuation.yield(.started)
                continuation.yield(.phase("Connecting to the runtime"))
                try? await Task.sleep(nanoseconds: 260_000_000)
                for (index, activity) in turn.activities.enumerated() {
                    var running = activity
                    running.status = .running
                    continuation.yield(.phase("Running \(activity.name)"))
                    continuation.yield(.activity(running))
                    try? await Task.sleep(nanoseconds: 240_000_000)
                    if index == 0 {
                        continuation.yield(.phase("Reading the tool result"))
                    }
                }
                var cursor = turn.text.startIndex
                while cursor < turn.text.endIndex {
                    if Task.isCancelled { break }
                    let step = Int.random(in: 4...13)
                    let end = turn.text.index(cursor, offsetBy: step, limitedBy: turn.text.endIndex) ?? turn.text.endIndex
                    continuation.yield(.delta(String(turn.text[cursor..<end])))
                    cursor = end
                    try? await Task.sleep(nanoseconds: UInt64(Int.random(in: 18...45)) * 1_000_000)
                }
                for activity in turn.activities {
                    continuation.yield(.activityUpdate(activity.id, activity.status, activity.result))
                    try? await Task.sleep(nanoseconds: 160_000_000)
                }
                if let blocked = turn.blocked {
                    continuation.yield(.blocked(blocked))
                }
                if let artifact = turn.artifacts.first {
                    continuation.yield(.artifact(artifact))
                }
                continuation.yield(.done(turn.text))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: SSE plumbing

    private func sse(path: String, method: String = "GET", body: Data? = nil) -> AsyncThrowingStream<SSEMessage, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    var request = URLRequest(url: try self.url(path))
                    request.httpMethod = method
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    if let body {
                        request.httpBody = body
                        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    }
                    let (bytes, response) = try await self.session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw RuntimeClientError.offline
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        throw RuntimeClientError.http(http.statusCode, path)
                    }

                    // `AsyncBytes.lines` drops the blank line that terminates an
                    // SSE frame, so read bytes and split on newlines ourselves.
                    var event = "message"
                    var data: [String] = []
                    var buffer: [UInt8] = []
                    func handle(_ rawLine: [UInt8]) {
                        var bytes = rawLine
                        if bytes.last == 0x0D { bytes.removeLast() }
                        let line = String(decoding: bytes, as: UTF8.self)
                        if line.isEmpty {
                            if !data.isEmpty {
                                continuation.yield(
                                    SSEMessage(event: event, data: data.joined(separator: "\n"))
                                )
                            }
                            event = "message"
                            data = []
                        } else if line.hasPrefix(":") {
                            return
                        } else if line.hasPrefix("event:") {
                            event = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            data.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                        }
                    }

                    for try await byte in bytes {
                        if Task.isCancelled { break }
                        if byte == 0x0A {
                            handle(buffer)
                            buffer.removeAll(keepingCapacity: true)
                        } else {
                            buffer.append(byte)
                        }
                    }
                    if !buffer.isEmpty { handle(buffer) }
                    if !data.isEmpty {
                        continuation.yield(SSEMessage(event: event, data: data.joined(separator: "\n")))
                    }
                    continuation.finish()
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: HTTP plumbing

    private func url(_ path: String) throws -> URL {
        guard let url = URL(string: path, relativeTo: URL(string: baseURL)) else {
            throw RuntimeClientError.badURL(path)
        }
        return url
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let (data, response) = try await session.data(from: try url(path))
        try Self.validate(response, data)
        return try decoder.decode(T.self, from: data)
    }

    private func post<T: Decodable>(_ path: String, json: [String: Any]) async throws -> T {
        let data = try JSONSerialization.data(withJSONObject: json)
        let (body, response) = try await request(path: path, method: "POST", body: data)
        try Self.validate(response, body)
        return try decoder.decode(T.self, from: body)
    }

    @discardableResult
    private func request(path: String, method: String, body: Data?) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: try url(path))
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        try Self.validate(response, data)
        return (data, response)
    }

    private static func validate(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw RuntimeClientError.offline }
        guard (200..<300).contains(http.statusCode) else {
            throw RuntimeClientError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }

    // MARK: Decoding helpers

    private static func messages(_ rows: [MessageRow]) -> [ChatMessage] {
        rows.map { row in
            ChatMessage(
                role: row.role == "user" ? .user : .assistant,
                text: row.content,
                date: Self.date(row.created_at)
            )
        }
    }

    private static func string(_ json: String, key: String) -> String? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object[key] as? String
    }

    private static func date(_ value: String?) -> Date {
        guard let value, !value.isEmpty else { return Date() }
        if let date = ISO8601DateFormatter().date(from: value) { return date }
        // SQLite writes `yyyy-MM-dd HH:mm:ss`; Python writes `…T…` with up to six
        // fractional digits. Try both before falling back to now.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return Date()
    }
}
