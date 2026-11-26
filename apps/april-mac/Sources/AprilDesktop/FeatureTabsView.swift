import SwiftUI

// MARK: - Shared chrome

struct FeatureScaffold<Content: View>: View {
    let title: String
    let subtitle: String
    var badge: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(Typeface.title)
                            .tracking(-0.4)
                            .foregroundStyle(Theme.ink)
                        Text(subtitle)
                            .font(Typeface.ui)
                            .foregroundStyle(Theme.muted)
                    }
                    if let badge {
                        Text(badge)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(Capsule().fill(Theme.accent.opacity(0.10)))
                            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.3), lineWidth: 0.5))
                    }
                    Spacer()
                }
                content()
            }
            .frame(maxWidth: 1080)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 30)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }
}

struct Chip: View {
    let text: String
    var color: Color = Theme.muted

    var body: some View {
        Text(text)
            .font(Typeface.micro)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(color.opacity(0.10)))
            .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.5))
    }
}

struct RouteMissingCard: View {
    let route: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Theme.muted.opacity(0.10))
                )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("Not wired")
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    Text(route)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)
                }
                Text(detail)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 620, alignment: .leading)
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
    }
}

private struct PanelCard<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title)
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
    }
}

// MARK: - Body

struct BodyTabView: View {
    @Environment(AppState.self) private var app
    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 12)]

    var body: some View {
        FeatureScaffold(
            title: "Body",
            subtitle: "Networked physical devices · april/body",
            badge: "READ-ONLY"
        ) {
            if app.devices.isEmpty {
                RouteMissingCard(
                    route: "GET /api/body",
                    detail: "Runtime.device_status() exists, but no route exposes it. Live mode does not invent device state; this tab stays empty until the route lands."
                )
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(app.devices) { device in
                        DeviceCard(device: device)
                    }
                }
            }

            PanelCard(title: "Actuation", trailing: "fail-closed") {
                VStack(spacing: 0) {
                    ActuationRow(pin: "RELAY 26", action: "Arm relay", risk: "high")
                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                    ActuationRow(pin: "SERVO 18", action: "Set angle 12°", risk: "high")
                }
                Text("april/body/esp32.py is read-only by design. No GPIO write path exists, so these controls are disabled rather than pretending a gate exists.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PanelCard(title: "Runtime events", trailing: "\(app.deviceEvents.count) recent") {
                if app.deviceEvents.isEmpty {
                    Text("No telemetry events on the bus yet.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(app.deviceEvents.suffix(8).reversed())) { event in
                            HStack(alignment: .top, spacing: 8) {
                                Text(event.type)
                                    .font(Typeface.metaMedium)
                                    .foregroundStyle(event.type == "telemetry" ? Theme.accent : Theme.muted)
                                    .frame(width: 62, alignment: .leading)
                                Text(event.message)
                                    .font(Typeface.meta)
                                    .foregroundStyle(Theme.bodyText)
                                    .lineLimit(2)
                                Spacer()
                                Text(Self.time(event.date))
                                    .font(Typeface.meta)
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(.vertical, 6)
                            if event.id != app.deviceEvents.suffix(8).last?.id {
                                Rectangle().fill(Theme.hairline.opacity(0.6)).frame(height: 0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}

private struct DeviceCard: View {
    @Environment(AppState.self) private var app
    let device: ESP32DeviceNode

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                StatusDot(color: device.online ? Theme.accent : Theme.muted, pulsing: device.online, size: 5)
                Text(device.name)
                    .font(Typeface.metaStrong)
                Text(device.online ? "online" : "offline")
                    .font(Typeface.micro)
                    .foregroundStyle(device.online ? Theme.accent : Theme.muted)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Chip(
                    text: "risk \(device.risk)",
                    color: device.risk == "high" ? Theme.ink : Theme.muted
                )
            }

            Text("\(device.kind) · \(device.address)")
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 12) {
                ForEach(device.metrics) { metric in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(metric.label.uppercased())
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                        Text(metric.value)
                            .font(Typeface.metaMedium)
                            .foregroundStyle(Theme.bodyText)
                    }
                }
                Spacer()
            }

            Sparkline(values: device.sparkline)
                .frame(height: 32)

            HStack {
                Button("Bind to prompt") { app.attachDevice(device) }
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .focusRing()
                Spacer()
                Text("telemetry")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
    }
}

private struct ActuationRow: View {
    let pin: String
    let action: String
    let risk: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: 20)
            Text(pin)
                .font(Typeface.meta)
                .foregroundStyle(Theme.bodyText)
                .frame(width: 78, alignment: .leading)
            Text(action)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
            Spacer()
            Chip(text: "risk \(risk)", color: Theme.accent)
            Text("disabled")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
        }
        .frame(minHeight: 38)
    }
}

// MARK: - Learning

struct LearningTabView: View {
    @Environment(AppState.self) private var app
    private let stages = ["Propose", "Validate", "Evaluate", "Commit"]

    var body: some View {
        FeatureScaffold(
            title: "Learning",
            subtitle: "april/learning · propose, validate, evaluate, commit"
        ) {
            PanelCard(title: "Engine path", trailing: "memory · device") {
                HStack(spacing: 7) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { index, stage in
                        HStack(spacing: 7) {
                            HStack(spacing: 5) {
                                Text("\(index + 1)")
                                    .font(Typeface.metaStrong)
                                    .foregroundStyle(Theme.accent)
                                Text(stage)
                                    .font(Typeface.micro)
                                    .foregroundStyle(Theme.bodyText)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(Capsule().fill(Theme.pill))
                            if index < stages.count - 1 {
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    Spacer()
                }
                Text("The workflow target can run the full probe + blind-selection loop, but that path needs an adapter passed into build(). The API does not wire one, so this screen does not claim probe data.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PanelCard(title: "Learn targets", trailing: "APRIL_LEARN_TARGETS") {
                if app.learnTargets.isEmpty {
                    Text("Not exposed by /api/status. The runtime reads APRIL_LEARN_TARGETS at startup.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                } else {
                    HStack(spacing: 6) {
                        ForEach(app.learnTargets, id: \.self) { target in
                            Chip(text: target, color: Theme.accent)
                        }
                    }
                }
            }

            PanelCard(title: "Lessons", trailing: "\(app.lessons.count) on disk") {
                if app.lessons.isEmpty {
                    Text("No lessons loaded. Lessons are appended to runs/lessons.jsonl; reading them needs a GET /api/lessons route.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 0) {
                        ForEach(app.lessons) { lesson in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Text(lesson.cue)
                                        .font(Typeface.metaMedium)
                                        .foregroundStyle(Theme.ink)
                                    Chip(text: lesson.target, color: Theme.accent)
                                    Spacer()
                                    Text(String(format: "%.2f", lesson.score))
                                        .font(Typeface.meta)
                                        .foregroundStyle(Theme.accent)
                                }
                                Text(lesson.evidence)
                                    .font(Typeface.micro)
                                    .foregroundStyle(Theme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(lesson.action)
                                    .font(Typeface.meta)
                                    .foregroundStyle(Theme.bodyText)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 8)
                            if lesson.id != app.lessons.last?.id {
                                Rectangle().fill(Theme.hairline.opacity(0.6)).frame(height: 0.5)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Workflows

struct WorkflowsTabView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        FeatureScaffold(
            title: "Workflows",
            subtitle: "Pipelines, subagents, and routines",
            badge: "PREVIEW"
        ) {
            RouteMissingCard(
                route: "POST /api/workflows/run",
                detail: "There is no workflow engine in build() and no route to start one. The cards below are fixtures that describe intended pipelines; nothing executes."
            )

            if app.workflows.isEmpty {
                Text("No workflows loaded.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.vertical, 8)
            } else {
                ForEach(app.workflows) { workflow in
                    PanelCard(title: workflow.name, trailing: workflow.mode) {
                        Text(workflow.summary)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { index, step in
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(spacing: 0) {
                                        ZStack {
                                            Circle()
                                                .fill(Theme.pill)
                                                .frame(width: 24, height: 24)
                                            Image(systemName: step.icon)
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(Theme.accent)
                                        }
                                        if index < workflow.steps.count - 1 {
                                            Rectangle()
                                                .fill(Theme.hairline)
                                                .frame(width: 1)
                                                .frame(minHeight: 18)
                                        }
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(step.title)
                                                .font(Typeface.uiMedium)
                                                .foregroundStyle(Theme.ink)
                                            Chip(text: step.kind, color: Theme.muted)
                                        }
                                        Text(step.detail)
                                            .font(Typeface.meta)
                                            .foregroundStyle(Theme.muted)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 4)
                            }
                        }

                        HStack {
                            Button("Use in prompt") { app.attachWorkflow(workflow) }
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.accent)
                                .buttonStyle(.plain)
                                .focusRing()
                            Spacer()
                            Text("no runner")
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Tools & MCP

struct ToolsTabView: View {
    @Environment(AppState.self) private var app
    @State private var testResult: [String: String] = [:]

    var body: some View {
        FeatureScaffold(
            title: "Tools & MCP",
            subtitle: "Registry, skills, plugins, hooks · april/tools"
        ) {
            PanelCard(title: "MCP servers", trailing: app.runtime.isLive ? "file-backed registry" : "demo records") {
                HStack {
                    if app.runtime.isLive {
                        Button("Add server") { app.mcpAddOpen = true }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                            .focusRing()
                    }
                    Spacer()
                    Text("CRUD does not spawn a server")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }

                if app.mcpServers.isEmpty {
                    Text("No servers registered.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(app.mcpServers) { server in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(server.enabled ? Theme.accent : Theme.muted)
                                        .frame(width: 5, height: 5)
                                    Text(server.name)
                                        .font(Typeface.metaMedium)
                                        .foregroundStyle(Theme.ink)
                                    Chip(text: server.transport, color: Theme.muted)
                                    if !server.enabled {
                                        Chip(text: "disabled", color: Theme.muted)
                                    }
                                    Spacer()
                                    if app.runtime.isLive {
                                        Button("Test") { test(server) }
                                            .font(Typeface.micro)
                                            .foregroundStyle(Theme.accent)
                                            .buttonStyle(.plain)
                                            .focusRing()
                                        Button("Delete") { delete(server) }
                                            .font(Typeface.micro)
                                            .foregroundStyle(Theme.muted)
                                            .buttonStyle(.plain)
                                            .focusRing()
                                    } else {
                                        Text("\(server.tools) tools")
                                            .font(Typeface.meta)
                                            .foregroundStyle(Theme.muted)
                                    }
                                }
                                Text(server.command.isEmpty ? server.url : server.command)
                                    .font(Typeface.meta)
                                    .foregroundStyle(Theme.muted)
                                    .lineLimit(1)
                                if let result = testResult[server.id] {
                                    Text(result)
                                        .font(Typeface.meta)
                                        .foregroundStyle(Theme.bodyText)
                                        .lineLimit(3)
                                }
                            }
                            .padding(.vertical, 7)
                            if server.id != app.mcpServers.last?.id {
                                Rectangle().fill(Theme.hairline.opacity(0.6)).frame(height: 0.5)
                            }
                        }
                    }
                }
            }

            PanelCard(title: "Skills", trailing: "\(app.skills.count) loaded") {
                if app.skills.isEmpty {
                    Text("No skills discovered for the workspace.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(app.skills) { skill in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "book.closed")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(skill.name)
                                            .font(Typeface.uiMedium)
                                            .foregroundStyle(Theme.ink)
                                        Chip(text: skill.scope, color: Theme.muted)
                                    }
                                    Text(skill.description)
                                        .font(Typeface.micro)
                                        .foregroundStyle(Theme.muted)
                                        .lineLimit(2)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
            }

            PanelCard(title: "Builtin tools", trailing: "\(app.tools.count)") {
                VStack(spacing: 0) {
                    ForEach(app.tools) { tool in
                        HStack(alignment: .top, spacing: 8) {
                            Text(tool.name)
                                .font(Typeface.metaMedium)
                                .foregroundStyle(Theme.bodyText)
                                .frame(width: 172, alignment: .leading)
                            Text(tool.description)
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(2)
                            Spacer()
                        }
                        .padding(.vertical, 5)
                    }
                }
            }

            PanelCard(title: "Workspace hooks", trailing: "load-time trust") {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.accent)
                    Text("APRIL_TRUST_WORKSPACE_HOOKS=0 · workspace hooks are untrusted unless the env var is 1 when the hook set loads.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("There is no runtime toggle; changing trust requires a restart.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func test(_ server: MCPServerItem) {
        Task {
            do {
                testResult[server.id] = try await app.client.testMCP(id: server.id)
            } catch {
                testResult[server.id] = error.localizedDescription
            }
        }
    }

    private func delete(_ server: MCPServerItem) {
        Task {
            do {
                try await app.client.deleteMCP(id: server.id)
                app.mcpServers = try await app.client.fetchMCP()
                testResult[server.id] = nil
            } catch {
                testResult[server.id] = error.localizedDescription
            }
        }
    }
}

// MARK: - Memory & Persona

struct MemoryTabView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""

    private let traits: [(String, WritableKeyPath<OceanVector, Int>)] = [
        ("Openness", \.openness),
        ("Conscientiousness", \.conscientiousness),
        ("Extraversion", \.extraversion),
        ("Agreeableness", \.agreeableness),
        ("Neuroticism", \.neuroticism)
    ]

    private var filteredPatterns: [MemoryPattern] {
        guard !query.isEmpty else { return app.patterns }
        return app.patterns.filter {
            $0.pattern.localizedCaseInsensitiveContains(query)
                || $0.tools.joined(separator: " ").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        FeatureScaffold(
            title: "Memory & Persona",
            subtitle: "april/memory · april/persona · profiles"
        ) {
            PanelCard(title: "OCEAN kernel", trailing: "local preview") {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(app.profiles) { profile in
                            Button(profile.name) { app.ocean = profile.ocean }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Profile: \(app.profiles.first(where: { $0.ocean == app.ocean })?.name ?? "Custom")")
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.bodyText)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.muted)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(Capsule().fill(Theme.pill))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    Spacer()
                    Text("temperature \(String(format: "%.2f", app.ocean.temperature))")
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.accent)
                }

                VStack(spacing: 8) {
                    ForEach(Array(traits.enumerated()), id: \.offset) { _, trait in
                        HStack(spacing: 10) {
                            Text(trait.0)
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                                .frame(width: 122, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(app.ocean[keyPath: trait.1]) },
                                    set: { app.ocean[keyPath: trait.1] = Int($0.rounded()) }
                                ),
                                in: 0...100,
                                step: 1
                            )
                            .tint(Theme.accent)
                            .accessibilityLabel(trait.0)
                            Text("\(app.ocean[keyPath: trait.1])")
                                .font(Typeface.meta)
                                .foregroundStyle(Theme.bodyText)
                                .frame(width: 26, alignment: .trailing)
                        }
                    }
                }

                Text("Sliders change this preview only. Writing a profile changes sampling temperature and guardrails, so it needs a validated write route before it can persist.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PanelCard(title: "Experience patterns", trailing: "\(app.patterns.count)") {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                    TextField("Filter patterns", text: $query)
                        .textFieldStyle(.plain)
                        .font(Typeface.micro)
                        .accessibilityLabel("Filter patterns")
                        .foregroundStyle(Theme.bodyText)
                }
                .fieldStyle()

                if filteredPatterns.isEmpty {
                    Text(app.patterns.isEmpty ? "No patterns recorded. Runtime never writes patterns; analyze_from_event_memory() is called outside a chat turn." : "No match.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 0) {
                        ForEach(filteredPatterns) { pattern in
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(pattern.pattern)
                                        .font(Typeface.meta)
                                        .foregroundStyle(Theme.bodyText)
                                    Text(pattern.tools.joined(separator: " → "))
                                        .font(Typeface.meta)
                                        .foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Text("×\(pattern.occurrences)")
                                    .font(Typeface.meta)
                                    .foregroundStyle(Theme.muted)
                                Chip(text: pattern.status, color: statusColor(pattern.status))
                                if app.runtime.isLive {
                                    Menu {
                                        Button("Approve") { set(pattern, "approved") }
                                        Button("Reject") { set(pattern, "rejected") }
                                        Button("Candidate") { set(pattern, "candidate") }
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 14))
                                            .foregroundStyle(Theme.muted)
                                            .frame(width: 24, height: 24)
                                            .contentShape(Rectangle())
                                    }
                                    .menuStyle(.borderlessButton)
                                    .fixedSize()
                                    .accessibilityLabel("Pattern actions")
                                }
                            }
                            .padding(.vertical, 7)
                            .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: pattern.status)
                            if pattern.id != filteredPatterns.last?.id {
                                Rectangle().fill(Theme.hairline.opacity(0.6)).frame(height: 0.5)
                            }
                        }
                    }
                }
                Text("Fact-level memory has no read route yet; only aggregate patterns are exposed.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "approved": Theme.accent
        case "rejected": Theme.accent
        default: Theme.muted
        }
    }

    private func set(_ pattern: MemoryPattern, _ status: String) {
        if let index = app.patterns.firstIndex(where: { $0.id == pattern.id }) {
            app.patterns[index].status = status
        }
        if app.runtime.isLive {
            Task {
                try? await app.client.setPatternStatus(id: pattern.id, status: status)
            }
        }
    }
}

// MARK: - Code

struct CodeTabView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedPath = "firmware/node_arm/main.cpp"
    @State private var mode: CodeMode = .diff
    @State private var note = ""
    @State private var commentLine: Int?
    @Namespace private var toggleNamespace

    private var selectedDiff: DiffFile? {
        app.diffs.first(where: { $0.path == selectedPath })
    }

    var body: some View {
        if app.diffs.isEmpty {
            FeatureScaffold(title: "Code", subtitle: "Workspace explorer · APRIL_WORKSPACE", badge: "NOT WIRED") {
                RouteMissingCard(
                    route: "GET /api/workspace/files",
                    detail: "There is no file, git, or diff route. Live mode shows nothing here instead of a fixture tree."
                )
            }
        } else {
            FeatureScaffold(
                title: "Code",
                subtitle: "Workspace explorer · read-only fixtures"
            ) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(app.files) { file in
                            FileNodeView(file: file, selected: $selectedPath)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .frame(width: 210, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 0.75)
                    )

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(selectedPath)
                                .font(Typeface.meta)
                                .foregroundStyle(Theme.bodyText)
                                .lineLimit(1)
                            Spacer()
                            if selectedDiff != nil {
                                segmented
                            }
                        }

                        if mode == .diff, let diff = selectedDiff {
                            diffView(diff)
                        } else {
                            sourceView
                        }

                        commentsCard
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var segmented: some View {
        HStack(spacing: 2) {
            segment("Diff", value: .diff)
            segment("Source", value: .source)
        }
        .padding(2)
        .background(Capsule().fill(Theme.pill))
    }

    private func segment(_ title: String, value: CodeMode) -> some View {
        Button {
            withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) { mode = value }
        } label: {
            Text(title)
                .font(Typeface.micro)
                .foregroundStyle(mode == value ? Theme.ink : Theme.muted)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background {
                    if mode == value {
                        Capsule()
                            .fill(Theme.card)
                            .matchedGeometryEffect(id: "codeMode", in: toggleNamespace)
                    }
                }
        }
        .buttonStyle(.plain)
        .focusRing()
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    private func diffView(_ diff: DiffFile) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("+\(diff.additions)")
                    .foregroundStyle(Theme.accent)
                Text("−\(diff.deletions)")
                    .foregroundStyle(Theme.accent)
                Spacer()
                Text("local notes")
                    .foregroundStyle(Theme.muted)
            }
            .font(Typeface.metaMedium)
            .padding(.horizontal, 10)
            .frame(height: 32)

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(diff.lines.enumerated()), id: \.element.id) { index, line in
                        DiffRow(
                            line: line,
                            number: index + 1,
                            commented: app.codeComments[diff.path]?.contains(where: { $0.hasPrefix("L\(index + 1):") }) ?? false,
                            onComment: {
                                commentLine = index + 1
                            }
                        )
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 400)
            .scrollIndicators(.hidden)
        }
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
    }

    private var sourceView: some View {
        ScrollView {
            Text(selectedPath.hasSuffix("main.cpp") ? MockData.firmwareCode : "# Fixture\n# \(selectedPath)\n\nLive workspace reads are not wired.")
                .font(Typeface.mono)
                .foregroundStyle(Theme.bodyText)
                .lineSpacing(Typeface.monoLineSpacing)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .frame(maxHeight: 400)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
    }

    private var commentsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Review notes")
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                Spacer()
                if let line = commentLine {
                    Chip(text: "line \(line)", color: Theme.accent)
                }
                Text("local only")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
            if let comments = app.codeComments[selectedPath], !comments.isEmpty {
                ForEach(comments, id: \.self) { comment in
                    Text(comment)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.bodyText)
                }
            }
            HStack(spacing: 8) {
                TextField("Note for this file…", text: $note)
                    .textFieldStyle(.plain)
                    .font(Typeface.micro)
                    .accessibilityLabel("Review note")
                    .fieldStyle()
                Button("Add") {
                    let prefix = commentLine.map { "L\($0): " } ?? ""
                    guard !note.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    app.codeComments[selectedPath, default: []].append(prefix + note)
                    note = ""
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing()
                .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
    }
}

private enum CodeMode { case diff, source }

private struct FileNodeView: View {
    let file: WorkspaceFile
    @Binding var selected: String
    @State private var open = true
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Button {
                if file.isDirectory {
                    open.toggle()
                } else {
                    selected = file.path
                }
            } label: {
                HStack(spacing: 5) {
                    if file.isDirectory {
                        Image(systemName: open ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 9)
                        Image(systemName: "folder")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    } else {
                        Spacer().frame(width: 9)
                        Image(systemName: "doc.text")
                            .font(.system(size: 13))
                            .foregroundStyle(selected == file.path ? Theme.accent : Theme.muted)
                    }
                    Text(file.name)
                        .font(Typeface.meta)
                        .foregroundStyle(selected == file.path ? Theme.ink : Theme.bodyText)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 5)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(selected == file.path ? Theme.hover : (hovering ? Theme.hover.opacity(0.5) : .clear))
                )
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(Motion.fade, value: hovering)
            }
            .buttonStyle(.plain)
            .focusRing()
            .accessibilityAddTraits(selected == file.path ? .isSelected : [])

            if file.isDirectory, open {
                ForEach(file.children) { child in
                    FileNodeView(file: child, selected: $selected)
                        .padding(.leading, 11)
                }
            }
        }
    }
}

private struct DiffRow: View {
    let line: DiffLine
    let number: Int
    let commented: Bool
    let onComment: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            Text("\(number)")
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .frame(width: 30, alignment: .trailing)
                .padding(.trailing, 8)

            Text(prefix)
                .font(Typeface.meta)
                .foregroundStyle(color)
                .frame(width: 12, alignment: .leading)

            Text(line.text.isEmpty ? " " : line.text)
                .font(Typeface.meta)
                .foregroundStyle(line.kind == .header ? Theme.muted : Theme.bodyText)
                .textSelection(.enabled)
            Spacer(minLength: 4)

            if hovering || commented {
                Button(action: onComment) {
                    Image(systemName: commented ? "bubble.left.fill" : "bubble.left")
                        .font(.system(size: 12))
                        .foregroundStyle(commented ? Theme.accent : Theme.muted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusRing()
                .accessibilityLabel("Comment on line \(number)")
                .padding(.trailing, 4)
            }
        }
        .frame(height: 22)
        .background(background)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Comment on line \(number)", action: onComment)
        }
    }

    private var prefix: String {
        switch line.kind {
        case .addition: "+"
        case .removal: "−"
        case .header: "@"
        case .context: " "
        }
    }

    private var color: Color {
        switch line.kind {
        case .addition: Theme.accent
        case .removal: Theme.ink
        case .header: Theme.muted
        case .context: Theme.muted
        }
    }

    private var background: Color {
        switch line.kind {
        case .addition: Theme.accent.opacity(0.07)
        case .removal: Theme.ink.opacity(0.06)
        case .header: Theme.pill.opacity(0.5)
        case .context: .clear
        }
    }
}
