import SwiftUI

// MARK: - Shared chrome

struct FeatureScaffold<Content: View>: View {
    let title: String
    let subtitle: String
    var badge: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(title: title, subtitle: subtitle, badge: badge)
                content()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 30)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }
}

/// Native split: a fixed source rail and one focused, scrolling detail pane.
struct SplitScaffold<Sidebar: View, Detail: View>: View {
    let title: String
    let subtitle: String
    var badge: String?
    @ViewBuilder var sidebar: () -> Sidebar
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: title, subtitle: subtitle, badge: badge)
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 12)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)

            HStack(spacing: 0) {
                sidebar()
                    .frame(width: 260)

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        detail()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

struct RouteMissingCard: View {
    let route: String
    let detail: String

    var body: some View {
        Callout(
            icon: "exclamationmark.triangle",
            title: "Not wired",
            code: route,
            detail: detail
        )
    }
}

private struct PanelCard<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        Card {
            CardHeader(title: title, trailing: trailing)
            CardContent(spacing: 12) {
                content()
            }
        }
    }
}

// MARK: - Body

struct BodyTabView: View {
    @Environment(AppState.self) private var app
    @State private var selectedID: String?

    private var selectedDevice: ESP32DeviceNode? {
        app.devices.first { $0.id == selectedID }
    }

    var body: some View {
        if app.devices.isEmpty {
            FeatureScaffold(
                title: "Body",
                subtitle: "Networked physical devices · april/body",
                badge: "READ-ONLY"
            ) {
                RouteMissingCard(
                    route: "GET /api/body",
                    detail: "Runtime.device_status() exists, but no route exposes it. Live mode does not invent device state; this tab stays empty until the route lands."
                )
            }
        } else {
            SplitScaffold(
                title: "Body",
                subtitle: "Networked physical devices · april/body",
                badge: "READ-ONLY"
            ) {
                SourceRail {
                    Text("\(app.devices.filter(\.online).count) online · \(app.devices.filter { !$0.online }.count) offline")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)

                    ForEach(app.devices) { device in
                        SourceRow(selected: selectedID == device.id) {
                            selectedID = device.id
                        } content: {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(device.online ? Theme.accent : Theme.muted)
                                    .frame(width: 5, height: 5)
                                Text(device.name)
                                    .font(Typeface.meta)
                                    .foregroundStyle(Theme.bodyText)
                                    .lineLimit(1)
                                Spacer()
                                Text("risk \(device.risk)")
                                    .font(Typeface.micro)
                                    .foregroundStyle(device.risk == "high" ? Theme.ink : Theme.muted)
                            }
                        }
                    }
                }
            } detail: {
                if let device = selectedDevice {
                    DeviceCard(device: device)
                    runtimeEvents
                    actuation
                }
            }
            .onAppear {
                if selectedDevice == nil { selectedID = app.devices.first?.id }
            }
        }
    }

    private var runtimeEvents: some View {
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
                            Separator(color: Theme.hairline.opacity(0.6))
                        }
                    }
                }
            }
        }
    }

    private var actuation: some View {
        PanelCard(title: "Actuation", trailing: "fail-closed") {
            VStack(spacing: 0) {
                ActuationRow(pin: "RELAY 26", action: "Arm relay", risk: "high")
                Separator()
                ActuationRow(pin: "SERVO 18", action: "Set angle 12°", risk: "high")
            }
            Text("april/body/esp32.py is read-only by design. No GPIO write path exists, so these controls are disabled rather than pretending a gate exists.")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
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
        Card {
            HStack(spacing: 6) {
                StatusDot(color: device.online ? Theme.accent : Theme.muted, pulsing: device.online, size: 5)
                Text(device.name)
                    .font(Typeface.metaStrong)
                Text(device.online ? "online" : "offline")
                    .font(Typeface.micro)
                    .foregroundStyle(device.online ? Theme.accent : Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Badge(
                    text: "risk \(device.risk)",
                    variant: device.risk == "high" ? .outline : .muted
                )
            }

            Text("\(device.kind) · \(device.address)")
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)

            CardContent(spacing: 10) {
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

                ChartContainer(
                    title: "Telemetry",
                    trailing: "recent samples",
                    height: 40
                ) {
                    Sparkline(values: device.sparkline, filled: true)
                }
            }

            CardFooter {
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
            Badge(text: "risk \(risk)", variant: .primary)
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

            HStack(alignment: .top, spacing: 24) {
                PanelCard(title: "Lessons", trailing: "\(app.lessons.count) on disk") {
                    if app.lessons.isEmpty {
                        EmptyState(
                            icon: "graduationcap",
                            title: "No lessons loaded",
                            detail: "Lessons are appended to runs/lessons.jsonl; reading them needs a GET /api/lessons route."
                        )
                    } else {
                        VStack(spacing: 0) {
                            ForEach(app.lessons) { lesson in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 8) {
                                        Text(lesson.cue)
                                            .font(Typeface.metaMedium)
                                            .foregroundStyle(Theme.ink)
                                        Badge(text: lesson.target, variant: .primary)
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
                                    Separator(color: Theme.hairline.opacity(0.6))
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                PanelCard(title: "Learn targets", trailing: "APRIL_LEARN_TARGETS") {
                    if app.learnTargets.isEmpty {
                        EmptyState(
                            icon: "target",
                            title: "No learn targets",
                            detail: "Not exposed by /api/status. The runtime reads APRIL_LEARN_TARGETS at startup."
                        )
                    } else {
                        HStack(spacing: 6) {
                            ForEach(app.learnTargets, id: \.self) { target in
                                Badge(text: target, variant: .primary)
                            }
                        }
                    }
                }
                .frame(width: 260)
            }
        }
    }
}

// MARK: - Workflows

struct WorkflowsTabView: View {
    @Environment(AppState.self) private var app
    @State private var dataInput = ""
    @State private var titleInput = ""
    @State private var submitting = false
    @State private var note: String?
    private let grid = [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)]

    var body: some View {
        FeatureScaffold(
            title: "Workflows",
            subtitle: "Pipelines, subagents, and routines",
            badge: "PREVIEW"
        ) {
            PanelCard(title: "Learn from data", trailing: "INTAKE") {
                Text("Paste data in any format. The model authors a workflow from it, the engine refines it, and the lesson goes to the library. Cards below are fixtures; nothing executes yet.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("Workflow title (optional)", text: $titleInput)
                    .textFieldStyle(.plain)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Workflow title")
                    .fieldStyle()

                TextEditor(text: $dataInput)
                    .font(Typeface.mono)
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 110)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Theme.pill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 0.75)
                    )
                    .accessibilityLabel("Data to learn from")

                HStack(spacing: 10) {
                    AprilButton(
                        variant: .primary,
                        size: .sm,
                        title: submitting ? "Authoring…" : "Send to learning",
                        isDisabled: submitting
                            || dataInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        Task { await submit() }
                    }
                    if let note {
                        Text(note)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                    }
                }
            }

            if app.workflows.isEmpty {
                EmptyState(icon: "arrow.triangle.branch", title: "No workflows loaded")
            } else {
                LazyVGrid(columns: grid, alignment: .leading, spacing: 24) {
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
                                                Badge(text: step.kind, variant: .muted)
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

    private func submit() async {
        submitting = true
        defer { submitting = false }
        note = await app.learnWorkflow(from: dataInput, title: titleInput)
        if note == nil {
            dataInput = ""
            titleInput = ""
        }
    }
}

// MARK: - Tools & MCP

struct ToolsTabView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var testResult: [String: String] = [:]
    @State private var skillsExpanded = false
    @State private var skillsBrowseOpen = false

    var body: some View {
        FeatureScaffold(
            title: "Tools & MCP",
            subtitle: "Registry, skills, plugins, hooks · april/tools"
        ) {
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

            HStack(alignment: .top, spacing: 24) {
                PanelCard(title: "Skills", trailing: "\(app.skills.count) loaded") {
                    HStack {
                        Button("Browse") { skillsBrowseOpen = true }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                            .focusRing()
                        Spacer()
                    }
                    if app.skills.isEmpty {
                        EmptyState(icon: "book.closed", title: "No skills discovered")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(skillsExpanded ? app.skills : Array(app.skills.prefix(5))) { skill in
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
                                            Badge(text: skill.scope, variant: .muted)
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
                            if app.skills.count > 5 {
                                Button(skillsExpanded ? "Show less" : "Show all (\(app.skills.count))") {
                                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) {
                                        skillsExpanded.toggle()
                                    }
                                }
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.accent)
                                .buttonStyle(.plain)
                                .focusRing()
                                .padding(.top, 4)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .sheet(isPresented: $skillsBrowseOpen) {
                    SkillsBrowseSheet().environment(app)
                }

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
                        EmptyState(icon: "server.rack", title: "No servers registered")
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
                                        Badge(text: server.transport, variant: .muted)
                                        if !server.enabled {
                                            Badge(text: "disabled", variant: .muted)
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
                                    Separator(color: Theme.hairline.opacity(0.6))
                                }
                            }
                        }
                    }
                }
                .frame(width: 360)
            }

            Callout(
                icon: "lock.shield",
                title: "Workspace hooks",
                code: "load-time trust",
                detail: "APRIL_TRUST_WORKSPACE_HOOKS=0 · workspace hooks are untrusted unless the env var is 1 when the hook set loads. There is no runtime toggle; changing trust requires a restart."
            )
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
            HStack(alignment: .top, spacing: 24) {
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

                    ChartContainer(
                        title: "Profile",
                        description: "0–100 per trait",
                        height: 96
                    ) {
                        BarChart(data: traits.map { trait in
                            ChartDatum(label: trait.0, value: Double(app.ocean[keyPath: trait.1]))
                        })
                    }

                    Text("Choosing a profile changes this preview only. Writing a profile changes sampling temperature and guardrails, so it needs a validated write route before it can persist.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 340)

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
                        EmptyState(
                            icon: "sparkle.magnifyingglass",
                            title: app.patterns.isEmpty ? "No patterns recorded" : "No match",
                            detail: app.patterns.isEmpty
                                ? "Runtime never writes patterns; analyze_from_event_memory() is called outside a chat turn."
                                : nil
                        )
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
                                    Badge(text: pattern.status, variant: statusVariant(pattern.status))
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
                                    Separator(color: Theme.hairline.opacity(0.6))
                                }
                            }
                        }
                    }
                    Text("Fact-level memory has no read route yet; only aggregate patterns are exposed.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func statusVariant(_ status: String) -> BadgeVariant {
        switch status {
        case "approved", "rejected": .primary
        default: .muted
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
    @State private var selectedPath = "firmware/node_arm/main.cpp"
    @State private var mode: CodeMode = .diff
    @State private var note = ""
    @State private var commentLine: Int?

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
                    .frame(width: 240, alignment: .topLeading)
                    .cardSurface()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(selectedPath)
                                .font(Typeface.meta)
                                .foregroundStyle(Theme.bodyText)
                                .lineLimit(1)
                            Spacer()
                            if selectedDiff != nil {
                                Tabs(selection: $mode, options: [(.diff, "Diff"), (.source, "Source")])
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

            Separator()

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
            .frame(maxHeight: 520)
            .scrollIndicators(.hidden)
        }
        .cardSurface()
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
        .frame(maxHeight: 520)
        .cardSurface()
    }

    private var commentsCard: some View {
        Card(padding: 12, spacing: 8) {
            CardHeader(title: "Review notes", trailing: "local only")
            if let line = commentLine {
                Badge(text: "line \(line)", variant: .primary)
            }
            CardContent(spacing: 8) {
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
        }
    }
}

private enum CodeMode: Hashable { case diff, source }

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
