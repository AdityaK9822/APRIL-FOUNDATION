import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared chrome

/// The page chrome every feature tab shares: a header over one scrolling
/// detail pane. The matching rail lives in the app sidebar (`TabRail`).
struct TabScaffold<Detail: View>: View {
    let title: String
    let subtitle: String
    var badge: String?
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: title, subtitle: subtitle, badge: badge)
                .padding(.horizontal, 24)
                .frame(height: TitleBand.height, alignment: .leading)

            Separator()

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

/// The current tab's rail, hosted in the shared sidebar.
struct TabRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        switch app.tab {
        case .body:
            BodyRail()
        case .learning:
            LearningRail()
        case .workflows:
            WorkflowsRail()
        case .tools:
            ToolsRail()
        case .memory:
            MemoryRail()
        case .code:
            CodeRail()
        case .home:
            EmptyView()
        }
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
    @State private var name = ""
    @State private var transport = "http"
    @State private var address = ""
    @State private var busy = false
    @State private var notice: String?
    @State private var noticeIsError = false

    private var selectedDevice: ESP32DeviceNode? {
        app.devices.first { $0.id == app.bodyPane }
    }

    private var canSubmit: Bool {
        app.runtime.isLive
            && !busy
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !address.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        TabScaffold(
            title: "Body",
            subtitle: "Networked physical devices · april/body",
            badge: "READ / WRITE"
        ) {
            if let device = selectedDevice {
                DetailHeader(
                    eyebrow: "Limb · \(device.kind)",
                    title: device.name
                )
                DeviceCard(device: device)
                connectionCard(device)
            } else {
                EmptyState(
                    icon: "cpu",
                    title: app.devices.isEmpty ? "No limbs yet" : "Select a limb",
                    detail: app.devices.isEmpty
                        ? "Register the ESP32 below: HTTP needs the station IP the firmware prints, serial needs the USB tty. The agent sees a new limb through body_read on its next call — no restart."
                        : "Pick a limb in the sidebar to read its telemetry or remove it."
                )
            }

            registerCard
            runtimeEvents
        }
        .task { await app.probeAllLimbs() }
        .onChange(of: transport) { _, value in
            guard value == "serial",
                  address.isEmpty || address.hasPrefix("http"),
                  let first = app.serialPorts.first
            else { return }
            address = first
        }
    }

    // MARK: Registration

    private var registerCard: some View {
        PanelCard(
            title: "Register a limb",
            trailing: app.limbsWired ? "persisted" : "not mounted"
        ) {
            Text("The id is the slug of the name, so “Bench Lamp” becomes bench-lamp — that is what the agent passes to body_write.")
                .font(Typeface.ui)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .fieldStyle()
                    .frame(maxWidth: 220)
                    .accessibilityLabel("Limb name")

                Picker("Transport", selection: $transport) {
                    Text("HTTP").tag("http")
                    Text("Serial").tag("serial")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
            }

            HStack(spacing: 8) {
                TextField(
                    transport == "http" ? "http://192.168.1.42/" : "/dev/cu.usbmodem1101",
                    text: $address
                )
                .textFieldStyle(.plain)
                .fieldStyle()
                .accessibilityLabel("Limb address")

                AprilButton(
                    variant: .primary,
                    size: .sm,
                    title: "Add limb",
                    systemImage: "plus",
                    isDisabled: !canSubmit
                ) {
                    Task { await register() }
                }
            }

            if transport == "serial" {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(
                            app.serialPorts.isEmpty
                                ? "No USB tty detected — plug the board in, then refresh."
                                : "Detected ports"
                        )
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        Spacer()
                        Button("Refresh") {
                            Task { await app.refreshLimbs() }
                        }
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                        .disabled(!app.runtime.isLive)
                    }
                    ForEach(app.serialPorts, id: \.self) { port in
                        Button {
                            address = port
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "cable.connector")
                                    .font(.system(size: 11, weight: .medium))
                                Text(port)
                                    .font(Typeface.micro)
                            }
                            .foregroundStyle(Theme.bodyText)
                            .padding(.horizontal, 8)
                            .frame(height: Control.xs)
                            .background(
                                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                    .fill(Theme.pill)
                            )
                        }
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                        .help("Use \(port)")
                    }
                }
            }

            if !app.runtime.isLive {
                Text("Demo mode: start the Python runtime to register a limb.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            } else if let notice {
                Text(notice)
                    .font(Typeface.micro)
                    .foregroundStyle(noticeIsError ? Theme.ink : Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func register() async {
        busy = true
        notice = nil
        defer { busy = false }
        let wanted = name.trimmingCharacters(in: .whitespaces)
        if let error = await app.registerLimb(
            name: wanted,
            transport: transport,
            address: address.trimmingCharacters(in: .whitespaces)
        ) {
            notice = error
            noticeIsError = true
            return
        }
        name = ""
        address = ""
        noticeIsError = false
        guard let added = app.devices.first(where: { $0.name == wanted }) else {
            notice = "Registered \(wanted)."
            app.bodyPane = app.devices.first?.id
            return
        }
        app.bodyPane = added.id
        notice = "Registered \(added.name). Probing…"
        await app.probeLimb(id: added.id)
        let online = app.devices.first { $0.id == added.id }?.online ?? false
        notice = online
            ? "\(added.name) answered."
            : "\(added.name) saved, but it did not answer — check the address."
    }

    // MARK: Selected limb

    private func connectionCard(_ device: ESP32DeviceNode) -> some View {
        PanelCard(
            title: "Connection",
            trailing: device.source == "registry" ? "added here" : "from .env"
        ) {
            HStack(spacing: 8) {
                Text(device.checked ? (device.online ? "online" : "unreachable") : "not probed")
                    .font(Typeface.micro)
                    .foregroundStyle(device.online ? Theme.accent : Theme.muted)
                if let error = device.error, !error.isEmpty {
                    Text(error)
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                }
                Spacer()
                AprilButton(
                    variant: .outline,
                    size: .sm,
                    title: "Read now",
                    systemImage: "arrow.clockwise",
                    isDisabled: !app.runtime.isLive
                ) {
                    Task { await app.probeLimb(id: device.id) }
                }
                if device.removable {
                    AprilButton(
                        variant: .outline,
                        size: .sm,
                        title: "Remove",
                        systemImage: "trash",
                        isDisabled: !app.runtime.isLive
                    ) {
                        Task { await remove(device) }
                    }
                }
            }

            if device.source == "env" {
                Text("Registered in .env (APRIL_ESP32_DEVICES / APRIL_SERIAL_DEVICES). Edit .env and restart to remove it.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !device.telemetry.isEmpty {
                Text(device.telemetry)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.bodyText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Theme.pill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 0.75)
                    )
            }
        }
    }

    private func remove(_ device: ESP32DeviceNode) async {
        if let error = await app.removeLimb(id: device.id) {
            notice = error
            noticeIsError = true
            return
        }
        if app.bodyPane == device.id { app.bodyPane = app.devices.first?.id }
        notice = "Removed \(device.name)."
        noticeIsError = false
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
                StatusDot(
                    color: device.online ? Theme.accent : Theme.muted,
                    size: 5
                )
                Text(device.checked ? (device.online ? "online" : "offline") : "not probed")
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
                    .focusRing().actionTarget()
                Spacer()
                Text("telemetry")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
        }
        .cursorGlow()
    }
}

/// The Body rail, hosted in the shared sidebar.
struct BodyRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupHeader(text: "Limbs") {
                Text("\(app.devices.filter(\.online).count)/\(app.devices.count) online")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            ForEach(app.devices) { device in
                SourceRow(
                    selected: app.bodyPane == device.id,
                    accessibilityValue: statusText(device)
                ) {
                    app.bodyPane = device.id
                } content: {
                    HStack(spacing: 7) {
                        Image(systemName: statusSymbol(device))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(dotColor(device))
                            .frame(width: 9)
                            .accessibilityHidden(true)
                        Text(device.name)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        Text(device.source == "registry" ? "added" : device.source)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }

            if app.devices.isEmpty {
                Text("No limbs registered")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
        }
        .onAppear(perform: selectFirst)
        .onChange(of: app.devices.count) { _, _ in selectFirst() }
    }

    private func selectFirst() {
        if app.bodyPane == nil || !app.devices.contains(where: { $0.id == app.bodyPane }) {
            app.bodyPane = app.devices.first?.id
        }
    }

    private func dotColor(_ device: ESP32DeviceNode) -> Color {
        guard device.checked else { return Theme.muted.opacity(0.4) }
        return device.online ? Theme.accent : Theme.muted
    }

    /// Filled/hollow/dotted rather than a colour-only dot, so reachability
    /// survives a colour deficiency.
    private func statusSymbol(_ device: ESP32DeviceNode) -> String {
        guard device.checked else { return "circle.dotted" }
        return device.online ? "circle.fill" : "circle"
    }

    private func statusText(_ device: ESP32DeviceNode) -> String {
        guard device.checked else { return "not probed" }
        return device.online ? "online" : "offline"
    }
}

// MARK: - Learning

struct LearningTabView: View {
    @Environment(AppState.self) private var app
    @State private var sessionChoice: String?
    @State private var sessionNote: String?
    @State private var sending = false
    @State private var reflectionNote: String?
    @State private var reflectionRunning = false
    private let stages = ["Propose", "Validate", "Evaluate", "Commit"]

    private var selectedLesson: LessonItem? {
        guard case .lesson(let id) = app.learningPane else { return nil }
        return app.lessons.first { $0.id == id }
    }

    var body: some View {
        TabScaffold(
            title: "Learning",
            subtitle: "april/learning · propose, validate, evaluate, commit"
        ) {
            switch app.learningPane {
            case .chats, nil:
                sessionIntake
            case .data:
                LearnFromDataCard()
            case .reflections:
                reflectionIntake
            case .lesson:
                if let lesson = selectedLesson {
                    lessonDetail(lesson)
                } else {
                    EmptyState(
                        icon: "graduationcap",
                        title: "No lessons loaded",
                        detail: "Admitted evidence writes lessons here."
                    )
                }
            }
            enginePath
            learnTargets
        }
    }

    private var sessionIntake: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(eyebrow: "Intake · chats", title: "Learn from chats")
            Card {
                Text("Pick a recorded chat. A judge decides whether it teaches a reusable pattern, then the learn targets run. Nothing learns passively unless the toggle below is on.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if app.savedSessions.isEmpty {
                    EmptyState(
                        icon: "bubble.left.and.bubble.right",
                        title: "No recorded chats",
                        detail: "Sessions appear here after their first turn."
                    )
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(app.savedSessions.prefix(6))) { session in
                            Button {
                                sessionChoice = sessionChoice == session.id ? nil : session.id
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: sessionChoice == session.id ? "largecircle.fill.circle" : "circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(sessionChoice == session.id ? Theme.accent : Theme.muted)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(session.title)
                                            .font(Typeface.meta)
                                            .foregroundStyle(Theme.bodyText)
                                            .lineLimit(1)
                                        Text("\(session.messageCount) messages")
                                            .font(Typeface.micro)
                                            .foregroundStyle(Theme.muted)
                                    }
                                    Spacer()
                                    if session.pinned {
                                        Image(systemName: "pin.fill")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                            .accessibilityAddTraits(sessionChoice == session.id ? .isSelected : [])
                            if session.id != app.savedSessions.prefix(6).last?.id {
                                Separator(color: Theme.hairline.opacity(0.6))
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        AprilButton(
                            variant: .primary,
                            size: .sm,
                            title: sending ? "Judging…" : "Send to learning",
                            isDisabled: sending || sessionChoice == nil || !app.runtime.isLive
                        ) {
                            Task { await sendSession() }
                        }
                        if let sessionNote {
                            Text(sessionNote)
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(2)
                        }
                    }
                }

                Toggle(isOn: Binding(
                    get: { app.passiveLearning },
                    set: { app.setPassiveLearning($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Learn in the background")
                            .font(Typeface.ui)
                            .foregroundStyle(Theme.bodyText)
                        Text("When on, admitted turns learn automatically. Off by default — learning is never silent.")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(!app.runtime.isLive)
                .opacity(app.runtime.isLive ? 1 : 0.5)
                .accessibilityLabel("Passive learning")
            }
        }
    }

    private var enginePath: some View {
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
    }

    private func lessonDetail(_ lesson: LessonItem) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(
                eyebrow: "Lesson · \(lesson.target)",
                title: lesson.cue,
                trailing: String(format: "%.2f", lesson.score)
            )
            Card {
                Text(lesson.evidence)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Separator(color: Theme.hairline.opacity(0.6))
                Text(lesson.action)
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.bodyText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private var learnTargets: some View {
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
    }

    private var reflectionIntake: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(eyebrow: "Intake · reflections", title: "Learn from reflections")
            Card {
                Text("Thinking traces captured from past turns. The judge admits only traces that show a reusable pattern, then the learn targets run.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    AprilButton(
                        variant: .outline,
                        size: .sm,
                        title: reflectionRunning ? "Judging…" : "Send reflections",
                        isDisabled: reflectionRunning
                    ) {
                        Task { await sendReflections() }
                    }
                    if let reflectionNote {
                        Text(reflectionNote)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private func sendSession() async {
        guard let id = sessionChoice,
              let session = app.savedSessions.first(where: { $0.id == id }) else { return }
        sending = true
        defer { sending = false }
        sessionNote = nil
        await app.sendToLearning(session)
        sessionNote = app.logs.last(where: { $0.type == "intake" })?.message
    }

    private func sendReflections() async {
        reflectionRunning = true
        defer { reflectionRunning = false }
        reflectionNote = await app.learnFromReflections()
    }
}

/// The Learning rail, hosted in the shared sidebar.
struct LearningRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupLabel(text: "Intake")
            intakeRow(.chats, icon: "bubble.left.and.bubble.right", title: "Selected chats")
            intakeRow(.data, icon: "doc.badge.arrow.up", title: "Data → workflow")
            intakeRow(.reflections, icon: "lightbulb", title: "Reflections")

            SourceGroupHeader(text: "Lessons") {
                Text("\(app.lessons.count)")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            ForEach(app.lessons) { lesson in
                SourceRow(selected: app.learningPane == .lesson(lesson.id)) {
                    app.learningPane = .lesson(lesson.id)
                } content: {
                    HStack(spacing: 8) {
                        Text(lesson.cue)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        Text(String(format: "%.2f", lesson.score))
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            if app.lessons.isEmpty { lessonsEmpty }
        }
        .onAppear {
            if case .lesson(let id) = app.learningPane,
               !app.lessons.contains(where: { $0.id == id }) {
                app.learningPane = .chats
            }
        }
    }

    private func intakeRow(_ value: LearningPane, icon: String, title: String) -> some View {
        SourceRow(selected: app.learningPane == value) {
            app.learningPane = value
        } content: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(app.learningPane == value ? Theme.accent : Theme.muted)
                    .frame(width: 14)
                Text(title)
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.bodyText)
                    .lineLimit(1)
                Spacer()
            }
        }
    }

    private var lessonsEmpty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "graduationcap")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.accent)
            Text("No lessons yet")
                .font(Typeface.metaMedium)
                .foregroundStyle(Theme.bodyText)
            Text("Admitted evidence writes lessons here — the cue, its evidence, and the action to reuse.")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .fill(Theme.pill)
        )
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }
}

/// Channel 2 shared by the Learning and Workflows tabs.
private struct LearnFromDataCard: View {
    @Environment(AppState.self) private var app
    @State private var dataInput = ""
    @State private var titleInput = ""
    @State private var submitting = false
    @State private var importing = false
    @State private var loadedFile: String?
    @State private var note: String?

    /// Plain-text formats plus PDF and RTF; unknown text files still decode.
    private static let importTypes: [UTType] = {
        var types: [UTType] = [.plainText, .pdf, .rtf, .json, .commaSeparatedText, .xml, .html]
        for ext in ["md", "markdown", "yaml", "yml", "log", "toml"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(eyebrow: "Intake · data", title: "Learn from data")
            Card {
                Text("Load a document. The model authors a workflow from it, the engine refines it, and the lesson goes to the library.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button("Choose file…") { importing = true }
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                        .accessibilityLabel("Choose a document to learn from")
                    Text("Markdown, text, CSV, JSON, PDF, RTF")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    if let loadedFile {
                        Text(loadedFile)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                TextField("Workflow title (optional)", text: $titleInput)
                    .textFieldStyle(.plain)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Workflow title")
                    .fieldStyle()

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
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: Self.importTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                load(url)
            case .failure(let error):
                note = error.localizedDescription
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
            loadedFile = nil
        }
    }

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            dataInput = try Self.extractText(from: url)
            if titleInput.trimmingCharacters(in: .whitespaces).isEmpty {
                titleInput = url.deletingPathExtension().lastPathComponent
            }
            loadedFile = url.lastPathComponent
            note = nil
        } catch {
            note = error.localizedDescription
        }
    }

    private static func extractText(from url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            guard let document = PDFDocument(url: url) else {
                throw readError("Could not open \(url.lastPathComponent) as a PDF.")
            }
            let text = (0..<document.pageCount)
                .compactMap { document.page(at: $0)?.string }
                .joined(separator: "\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw readError("\(url.lastPathComponent) has no extractable text.")
            }
            return text
        }
        if ext == "rtf" || ext == "rtfd" {
            if let attributed = try? NSAttributedString(
                url: url,
                options: [:],
                documentAttributes: nil
            ) {
                return attributed.string
            }
        }
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        if let text = try? String(contentsOf: url, encoding: .isoLatin1) {
            return text
        }
        throw readError("Could not read \(url.lastPathComponent) as text.")
    }

    private static func readError(_ message: String) -> NSError {
        NSError(domain: "APRIL", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

// MARK: - Workflows

struct WorkflowsTabView: View {
    @Environment(AppState.self) private var app

    private var selectedWorkflow: AIWorkflow? {
        guard case .pipeline(let id) = app.workflowPane else { return nil }
        return app.workflows.first { $0.id == id }
    }

    var body: some View {
        TabScaffold(
            title: "Workflows",
            subtitle: "Workflows, subagents, and routines",
            badge: "PREVIEW"
        ) {
            switch app.workflowPane {
            case .intake, nil:
                LearnFromDataCard()
            case .pipeline:
                if let workflow = selectedWorkflow {
                    DetailHeader(
                        eyebrow: "Workflow · \(workflow.mode)",
                        title: workflow.name,
                        trailing: "preview"
                    )
                    workflowCard(workflow)
                } else {
                    EmptyState(
                        icon: "arrow.triangle.branch",
                        title: "No workflows loaded",
                        detail: "Workflows appear in the sidebar once the runtime exposes them."
                    )
                }
            }
        }
        .onAppear {
            if app.workflowPane == nil {
                app.workflowPane = app.workflows.first.map { .pipeline($0.id) } ?? .intake
            }
        }
    }

    private func workflowCard(_ workflow: AIWorkflow) -> some View {
        Card {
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
                    .focusRing().actionTarget()
                Spacer()
                Text("not runnable yet")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

}

/// The Workflows rail, hosted in the shared sidebar.
struct WorkflowsRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupLabel(text: "Intake")
            SourceRow(selected: app.workflowPane == .intake) {
                app.workflowPane = .intake
            } content: {
                HStack(spacing: 7) {
                    Image(systemName: "doc.badge.arrow.up")
                        .font(.system(size: 12))
                        .foregroundStyle(app.workflowPane == .intake ? Theme.accent : Theme.muted)
                        .frame(width: 14)
                    Text("Data → workflow")
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.bodyText)
                        .lineLimit(1)
                    Spacer()
                }
            }

            SourceGroupHeader(text: "Workflows") {
                Text("\(app.workflows.count)")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            ForEach(app.workflows) { workflow in
                SourceRow(selected: app.workflowPane == .pipeline(workflow.id)) {
                    app.workflowPane = .pipeline(workflow.id)
                } content: {
                    HStack(spacing: 8) {
                        Text(workflow.name)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        Text(workflow.mode)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            if app.workflows.isEmpty {
                Text("No workflows loaded")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
        .onAppear(perform: selectDefault)
        .onChange(of: app.workflows.count) { _, _ in selectDefault() }
    }

    private func selectDefault() {
        switch app.workflowPane {
        case .intake:
            break
        case .pipeline(let id) where app.workflows.contains(where: { $0.id == id }):
            break
        default:
            app.workflowPane = app.workflows.first.map { .pipeline($0.id) } ?? .intake
        }
    }
}

// MARK: - Tools & MCP

struct ToolsTabView: View {
    @Environment(AppState.self) private var app
    @State private var testResult: [String: String] = [:]
    @State private var skillText: String?
    @State private var skillLoading = false
    @State private var skillFailed = false

    var body: some View {
        TabScaffold(
            title: "Tools & MCP",
            subtitle: "Registry, skills, plugins, hooks · april/tools"
        ) {
            detail
        }
        .onAppear(perform: selectDefault)
        .task(id: app.toolPane) {
            guard app.runtime.isLive, case .skill(let name) = app.toolPane else {
                skillText = nil
                skillLoading = false
                skillFailed = false
                return
            }
            skillText = nil
            skillLoading = true
            skillFailed = false
            defer { skillLoading = false }
            do {
                skillText = try await app.client.fetchSkillText(name: name)
            } catch {
                skillFailed = true
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch app.toolPane {
        case .tool(let name):
            if let tool = app.tools.first(where: { $0.name == name }) {
                DetailHeader(eyebrow: "Builtin tool", title: tool.name)
                Text(tool.description)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.bodyText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 820, alignment: .leading)
            }
        case .skill(let name):
            if let skill = app.skills.first(where: { $0.name == name }) {
                DetailHeader(eyebrow: "Skill · \(skill.scope)", title: skill.name)
                if let skillText {
                    Card(padding: 20, spacing: 0) {
                        MarkdownView(text: skillText, measure: nil)
                    }
                } else {
                    Text(skill.description)
                        .font(Typeface.ui)
                        .foregroundStyle(Theme.bodyText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 820, alignment: .leading)
                    if skillLoading {
                        Text("Loading full skill text…")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    } else if skillFailed {
                        Text("Full skill text unavailable.")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                }
                Text("Loaded through load_skill when a request matches. Only the skills in the sidebar are discovered in this workspace.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .server(let id):
            if let server = app.mcpServers.first(where: { $0.id == id }) {
                DetailHeader(eyebrow: "MCP server", title: server.name)
                HStack(spacing: 6) {
                    Badge(text: server.transport, variant: .muted)
                    Badge(text: server.enabled ? "enabled" : "disabled", variant: server.enabled ? .primary : .muted)
                }
                Text(server.command.isEmpty ? server.url : server.command)
                    .font(Typeface.mono)
                    .foregroundStyle(Theme.bodyText)
                    .lineLimit(2)
                    .textSelection(.enabled)

                if app.runtime.isLive {
                    HStack(spacing: 12) {
                        Button("Test") { test(server) }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                        Button("Delete") { delete(server) }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                    }
                    if let result = testResult[server.id] {
                        Text(result)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text("The registry is file-backed. Testing or deleting does not spawn or connect a server.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case nil:
            EmptyState(
                icon: "wrench.and.screwdriver",
                title: "Select a tool, skill, or server",
                detail: nil
            )
        }
    }

    private func selectDefault() {
        guard app.toolPane == nil else { return }
        if let tool = app.tools.first {
            app.toolPane = .tool(tool.name)
        } else if let skill = app.skills.first {
            app.toolPane = .skill(skill.name)
        } else if let server = app.mcpServers.first {
            app.toolPane = .server(server.id)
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
                app.toolPane = nil
                selectDefault()
            } catch {
                testResult[server.id] = error.localizedDescription
            }
        }
    }
}

/// The Tools rail, hosted in the shared sidebar.
struct ToolsRail: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var skillsExpanded = false
    @State private var skillsBrowseOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if !app.tools.isEmpty {
                SourceGroupHeader(text: "Builtin tools") {
                    Text("\(app.tools.count)")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }
                ForEach(app.tools) { tool in
                    SourceRow(selected: app.toolPane == .tool(tool.name)) {
                        app.toolPane = .tool(tool.name)
                    } content: {
                        HStack(spacing: 7) {
                            Image(systemName: "wrench")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.muted)
                                .frame(width: 14)
                            Text(tool.name)
                                .font(Typeface.meta)
                                .foregroundStyle(Theme.bodyText)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                }
            }

            SourceGroupHeader(text: "Skills") {
                Button("Browse") { skillsBrowseOpen = true }
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .focusRing().actionTarget()
            }

            ForEach(skillsExpanded ? app.skills : Array(app.skills.prefix(5))) { skill in
                SourceRow(selected: app.toolPane == .skill(skill.name)) {
                    app.toolPane = .skill(skill.name)
                } content: {
                    HStack(spacing: 7) {
                        Image(systemName: "book.closed")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 14)
                        Text(skill.name)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            if app.skills.isEmpty {
                Text("No skills discovered")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            } else if app.skills.count > 5 {
                Button(skillsExpanded ? "Show less" : "Show all (\(app.skills.count))") {
                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) {
                        skillsExpanded.toggle()
                    }
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing().actionTarget()
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }

            SourceGroupHeader(text: "MCP servers") {
                if app.runtime.isLive {
                    Button("Add") { app.mcpAddOpen = true }
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                }
            }

            ForEach(app.mcpServers) { server in
                SourceRow(
                    selected: app.toolPane == .server(server.id),
                    accessibilityValue: server.enabled ? "enabled" : "disabled"
                ) {
                    app.toolPane = .server(server.id)
                } content: {
                    HStack(spacing: 7) {
                        Image(systemName: server.enabled ? "circle.fill" : "circle")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(server.enabled ? Theme.accent : Theme.muted)
                            .frame(width: 9)
                            .accessibilityHidden(true)
                        Text(server.name)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        if !server.enabled {
                            Text("disabled")
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            if app.mcpServers.isEmpty {
                Text("No servers registered")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
        .sheet(isPresented: $skillsBrowseOpen) {
            SkillsBrowseSheet().environment(app)
        }
        .onAppear(perform: selectDefault)
    }

    private func selectDefault() {
        guard app.toolPane == nil else { return }
        if let tool = app.tools.first {
            app.toolPane = .tool(tool.name)
        } else if let skill = app.skills.first {
            app.toolPane = .skill(skill.name)
        } else if let server = app.mcpServers.first {
            app.toolPane = .server(server.id)
        }
    }
}

// MARK: - Memory & Persona

struct MemoryTabView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let traits: [(String, WritableKeyPath<OceanVector, Int>)] = [
        ("Openness", \.openness),
        ("Conscientiousness", \.conscientiousness),
        ("Extraversion", \.extraversion),
        ("Agreeableness", \.agreeableness),
        ("Neuroticism", \.neuroticism)
    ]

    var body: some View {
        TabScaffold(
            title: "Memory & Persona",
            subtitle: "april/memory · april/persona · profiles"
        ) {
            switch app.memoryPane {
            case .profile, nil:
                oceanKernel
            case .pattern(let id):
                if let pattern = app.patterns.first(where: { $0.id == id }) {
                    patternDetail(pattern)
                } else {
                    oceanKernel
                }
            }
        }
    }

    private var oceanKernel: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(
                eyebrow: "Persona · local preview",
                title: "OCEAN kernel",
                trailing: "temperature \(String(format: "%.2f", app.ocean.temperature))"
            )
            Card {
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
                }

                ChartContainer(
                    title: "Profile",
                    description: "0–100 per trait",
                    height: 128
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
        }
    }

    private func patternDetail(_ pattern: MemoryPattern) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(
                eyebrow: "Pattern · \(pattern.status)",
                title: pattern.pattern,
                trailing: "×\(pattern.occurrences)"
            )
            Card {
                Text(pattern.tools.joined(separator: " → "))
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if app.runtime.isLive {
                    HStack(spacing: 12) {
                        Button("Approve") { set(pattern, "approved") }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                        Button("Reject") { set(pattern, "rejected") }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                        Button("Candidate") { set(pattern, "candidate") }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                    }
                }

                Text("Fact-level memory has no read route yet; only aggregate patterns are exposed.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: pattern.status)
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

/// The Memory rail, hosted in the shared sidebar.
struct MemoryRail: View {
    @Environment(AppState.self) private var app
    @State private var query = ""

    private var filteredPatterns: [MemoryPattern] {
        guard !query.isEmpty else { return app.patterns }
        return app.patterns.filter {
            $0.pattern.localizedCaseInsensitiveContains(query)
                || $0.tools.joined(separator: " ").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupLabel(text: "Persona")
            SourceRow(selected: app.memoryPane == .profile) {
                app.memoryPane = .profile
            } content: {
                HStack(spacing: 7) {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 14)
                    Text("Persona profile")
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.bodyText)
                        .lineLimit(1)
                    Spacer()
                }
            }

            SourceGroupHeader(text: "Patterns") {
                Text("\(app.patterns.count)")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                TextField("Filter patterns", text: $query)
                    .textFieldStyle(.plain)
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.bodyText)
                    .accessibilityLabel("Filter patterns")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .fieldStyle()
            .padding(.bottom, 4)

            ForEach(filteredPatterns) { pattern in
                SourceRow(selected: app.memoryPane == .pattern(pattern.id)) {
                    app.memoryPane = .pattern(pattern.id)
                } content: {
                    HStack(spacing: 7) {
                        Text(pattern.pattern)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        Text("×\(pattern.occurrences)")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            if filteredPatterns.isEmpty {
                Text(app.patterns.isEmpty ? "No patterns recorded" : "No match")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
        .onAppear {
            if case .pattern(let id) = app.memoryPane,
               !app.patterns.contains(where: { $0.id == id }) {
                app.memoryPane = .profile
            }
        }
    }
}

// MARK: - Code

struct CodeTabView: View {
    @Environment(AppState.self) private var app
    @State private var mode: CodeMode = .diff
    @State private var note = ""
    @State private var commentLine: Int?

    private var selectedDiff: DiffFile? {
        app.diffs.first(where: { $0.path == app.codePane })
    }

    private var selectedName: String {
        app.codePane.split(separator: "/").last.map(String.init) ?? app.codePane
    }

    var body: some View {
        TabScaffold(
            title: "Code",
            subtitle: "Workspace explorer · read-only",
            badge: app.files.isEmpty ? "NOT WIRED" : nil
        ) {
            if app.files.isEmpty {
                EmptyState(
                    icon: "folder",
                    title: "No workspace mounted",
                    detail: "Live mode has no file, git, or diff route yet (GET /api/workspace/files). Demo mode shows the fixture tree."
                )
            } else {
                DetailHeader(
                    eyebrow: "Workspace · read-only",
                    title: selectedName,
                    trailing: selectedDiff.map { "+\($0.additions) −\($0.deletions)" }
                )

                HStack {
                    Text(app.codePane)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)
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
        }
    }

    private func diffView(_ diff: DiffFile) -> some View {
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
        .cardSurface()
    }

    private var sourceView: some View {
        ScrollView {
            Text(app.codePane.hasSuffix("main.cpp") ? MockData.firmwareCode : "# Fixture\n# \(app.codePane)\n\nLive workspace reads are not wired.")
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
                if let comments = app.codeComments[app.codePane], !comments.isEmpty {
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
                        app.codeComments[app.codePane, default: []].append(prefix + note)
                        note = ""
                    }
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .focusRing().actionTarget()
                    .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// The Code rail, hosted in the shared sidebar.
struct CodeRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupHeader(text: "Workspace") {
                Text("read-only")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
            ForEach(app.files) { file in
                FileNodeView(file: file, selected: app.codePane) { path in
                    app.codePane = path
                }
            }
            if app.files.isEmpty {
                Text("No files mounted")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
    }
}

private enum CodeMode: Hashable { case diff, source }

private struct FileNodeView: View {
    let file: WorkspaceFile
    let selected: String
    let onSelect: (String) -> Void
    @State private var open = true

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceRow(selected: !file.isDirectory && selected == file.path) {
                if file.isDirectory {
                    open.toggle()
                } else {
                    onSelect(file.path)
                }
            } content: {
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
            }

            if file.isDirectory, open {
                ForEach(file.children) { child in
                    FileNodeView(file: child, selected: selected, onSelect: onSelect)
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
                .focusRing().actionTarget()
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
