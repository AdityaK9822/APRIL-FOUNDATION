import Foundation

// MARK: - Transport types

struct SSEMessage {
    var event: String
    var data: String
}

enum ChatStreamEvent {
    case started
    case reasoning(ReasoningSummary)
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
}

private struct SessionsEnvelope: Decodable {
    let sessions: [SessionRow]
}

private struct SessionRow: Decodable {
    let id: String
    let created_at: String?
    let message_count: Int?
}

private struct SessionPayload: Decodable {
    let session_id: String
    let messages: [MessageRow]
}

private struct MessageRow: Decodable {
    let role: String
    let content: String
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

    func chat(prompt: String, sessionID: String) -> AsyncStream<ChatStreamEvent> {
        AsyncStream { continuation in
            let task = Task { @MainActor [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    let body = try JSONSerialization.data(
                        withJSONObject: ["message": prompt, "session_id": sessionID]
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
        let envelope: SessionsEnvelope = try await get("/api/sessions?limit=100")
        return envelope.sessions.map {
            LiveSessionRow(
                id: $0.id,
                date: Self.date($0.created_at),
                messageCount: $0.message_count ?? 0,
                title: nil
            )
        }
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
        let _: [String: String] = try await post("/api/session/restore", json: ["session_id": id])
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

    // MARK: Demo stream

    func demoChat(prompt: String) -> AsyncStream<ChatStreamEvent> {
        AsyncStream { continuation in
            let task = Task { @MainActor in
                let turn = MockData.reply(for: prompt)
                continuation.yield(.started)
                try? await Task.sleep(nanoseconds: 260_000_000)
                if let reasoning = turn.reasoning {
                    continuation.yield(.reasoning(reasoning))
                }
                for activity in turn.activities {
                    var running = activity
                    running.status = .running
                    continuation.yield(.activity(running))
                    try? await Task.sleep(nanoseconds: 240_000_000)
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

                    var event = "message"
                    var data: [String] = []
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if line.isEmpty {
                            if !data.isEmpty {
                                continuation.yield(SSEMessage(event: event, data: data.joined(separator: "\n")))
                            }
                            event = "message"
                            data = []
                            continue
                        }
                        if line.hasPrefix(":") { continue }
                        if line.hasPrefix("event:") {
                            event = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            data.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                        }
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
                text: row.content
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
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: value) ?? Date()
    }
}
