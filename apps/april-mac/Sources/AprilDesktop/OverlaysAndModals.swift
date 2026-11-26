import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - ⌘K palette

struct PaletteOverlay: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var filter: PaletteFilter = .all
    @State private var hoveringItem: PaletteItem.ID?
    @FocusState private var focused: Bool
    @Namespace private var filterNamespace

    private var results: [PaletteItem] {
        app.paletteItems
            .filter { matches($0, filter: filter) }
            .filter {
                query.isEmpty
                    || $0.title.localizedCaseInsensitiveContains(query)
                    || $0.subtitle.localizedCaseInsensitiveContains(query)
            }
            .prefix(40)
            .map { $0 }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.16)
                .ignoresSafeArea()
                .onTapGesture { app.paletteOpen = false }

            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.muted)
                    TextField("Search sessions, devices, lessons, tools…", text: $query)
                        .textFieldStyle(.plain)
                        .font(Typeface.prompt)
                        .focused($focused)
                        .accessibilityLabel("Search sessions, devices, lessons, tools")
                        .onSubmit {
                            if let first = results.first { app.activate(first) }
                        }
                    Kbd(keys: "esc")
                }
                .padding(.horizontal, 16)
                .frame(height: 56)

                Rectangle().fill(Theme.hairline).frame(height: 0.5)

                HStack(spacing: 2) {
                    ForEach(PaletteFilter.allCases) { item in
                        Button {
                            withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) { filter = item }
                        } label: {
                            Text(item.rawValue)
                                .font(Typeface.micro)
                                .foregroundStyle(filter == item ? Theme.ink : Theme.muted)
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background {
                                    if filter == item {
                                        Capsule()
                                            .fill(Theme.hover)
                                            .matchedGeometryEffect(id: "paletteFilter", in: filterNamespace)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .focusRing()
                        .accessibilityAddTraits(filter == item ? .isSelected : [])
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                Rectangle().fill(Theme.hairline).frame(height: 0.5)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        if results.isEmpty {
                            Text("Nothing matches.")
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                                .padding(18)
                        } else {
                            ForEach(results) { item in
                                Button {
                                    app.activate(item)
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(Theme.accent)
                                            .frame(width: 18)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.title)
                                                .font(Typeface.ui)
                                                .foregroundStyle(Theme.ink)
                                                .lineLimit(1)
                                            Text(item.subtitle)
                                                .font(Typeface.micro)
                                                .foregroundStyle(Theme.muted)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(label(for: item.kind))
                                            .font(Typeface.micro)
                                            .foregroundStyle(Theme.muted)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 44)
                                    .background(hoveringItem == item.id ? Theme.hover.opacity(0.6) : .clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .focusRing()
                                .onHover { hoveringItem = $0 ? item.id : nil }
                                .animation(Motion.fade, value: hoveringItem)
                                .accessibilityLabel("\(item.title), \(label(for: item.kind))")
                            }
                        }
                    }
                }
                .frame(maxHeight: 360)
                .scrollIndicators(.hidden)
            }
            .frame(width: 640)
            .background(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
            .accessibilityAddTraits(.isModal)
            .onAppear { focused = true }
            .onExitCommand { app.paletteOpen = false }
        }
    }

    private func matches(_ item: PaletteItem, filter: PaletteFilter) -> Bool {
        switch filter {
        case .all: true
        case .sessions: item.kind == .session
        case .devices: item.kind == .device
        case .lessons: item.kind == .lesson
        case .workflows: item.kind == .workflow
        case .code: item.kind == .file
        }
    }

    private func label(for kind: PaletteKind) -> String {
        switch kind {
        case .tab: "tab"
        case .session: "session"
        case .tool: "tool"
        case .skill: "skill"
        case .lesson: "lesson"
        case .device: "device"
        case .workflow: "workflow"
        case .file: "file"
        }
    }
}

// MARK: - Turn inspector

struct TurnInspectorPanel: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var toolCalls: Int {
        app.messages.reduce(0) { $0 + $1.activities.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Turn inspector")
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                Spacer()
                ChromeIconButton(system: "xmark", size: 24) {
                    withAnimation(Motion.enabled(Motion.overlay, reduce: reduceMotion)) { app.inspectorOpen = false }
                }
            }

            VStack(spacing: 7) {
                row("runtime", app.runtime.label)
                row("session", app.sessionID)
                row("messages", "\(app.messages.count)")
                row("tool calls", "\(toolCalls)")
                row("tokens", "\(app.usage.total)")
                row("calls", "\(app.usage.calls)")
                row("cost", String(format: "$%.4f", app.usage.cost))
                row("persona", app.runtime.isLive ? "read-only · profile file" : "APRIL · temp 0.69")
            }

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            MicroLabel(text: "Recent events")
            if app.deviceEvents.isEmpty {
                Text("Nothing on the bus yet.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            } else {
                ForEach(Array(app.deviceEvents.suffix(4).reversed())) { event in
                    HStack(alignment: .top, spacing: 6) {
                        Text(event.type)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 52, alignment: .leading)
                        Text(event.message)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                    }
                }
            }

            Text(app.runtime.isLive
                 ? "Usage from /api/tokens. Persona rules are not exposed by the API."
                 : "Demo values. Connect the FastAPI front door for live usage.")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 340)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.10), radius: 14, y: 6)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
            Spacer()
            Text(value)
                .font(Typeface.meta)
                .foregroundStyle(Theme.bodyText)
                .lineLimit(1)
        }
    }
}

// MARK: - Settings

struct ConfigSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var portText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Runtime bridge")
                    .font(Typeface.assistantHeading)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Chip(
                    text: app.runtime.isLive ? "LIVE" : "DEMO",
                    color: app.runtime.isLive ? Theme.accent : Theme.muted
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                MicroLabel(text: "FastAPI endpoint")
                HStack(spacing: 8) {
                    Text("127.0.0.1 :")
                        .font(Typeface.mono)
                        .foregroundStyle(Theme.muted)
                    TextField("8000", text: $portText)
                        .textFieldStyle(.plain)
                        .font(Typeface.mono)
                        .accessibilityLabel("API port")
                        .frame(width: 70)
                        .padding(.horizontal, 8)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.pill))
                        .overlay(Capsule().strokeBorder(Theme.inputBorder, lineWidth: 1))
                    AprilButton(variant: .link, size: .sm, title: "Reconnect") {
                        if let port = Int(portText), (1...65535).contains(port) {
                            app.client.port = port
                            app.endpoint = "127.0.0.1:\(port)"
                            dismiss()
                            Task { await app.reconnect() }
                        }
                    }
                    Spacer()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                MicroLabel(text: "Start the front door")
                HStack {
                    Text("python3 -m april.cli.main --api")
                        .font(Typeface.mono)
                        .foregroundStyle(Theme.bodyText)
                        .textSelection(.enabled)
                    Spacer()
                    AprilButton(variant: .link, size: .sm, title: "Copy") {
                        app.copy("python3 -m april.cli.main --api")
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.pill))
                Text("Run it from the repo root. The app probes /healthz on launch and after Reconnect; it never starts the server itself.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                MicroLabel(text: "Appearance")
                Picker(
                    "",
                    selection: Binding(
                        get: { app.themeMode },
                        set: { app.setTheme($0) }
                    )
                ) {
                    ForEach(ThemeMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
                .accessibilityLabel("Appearance")
            }

            HStack(spacing: 6) {
                Image(systemName: "lock")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                Text("The app never reads .env and never displays OPENAI_API_KEY. Model and key stay with the Python runtime.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 460)
        .background(Theme.canvas)
        .onAppear { portText = String(app.client.port) }
    }
}

// MARK: - MCP add

struct MCPAddSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var transport = "stdio"
    @State private var command = ""
    @State private var url = ""
    @State private var error: String?

    private var valid: Bool {
        !name.isEmpty && (transport == "stdio" ? !command.isEmpty : !url.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add MCP server")
                .font(Typeface.assistantHeading)
                .foregroundStyle(Theme.ink)
            Text("Writes the registry file. Nothing is spawned or connected here.")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)

            field("Name", text: $name, placeholder: "filesystem")
            HStack {
                Text("Transport")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 70, alignment: .leading)
                Picker("", selection: $transport) {
                    Text("stdio").tag("stdio")
                    Text("http").tag("http")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 160)
                .accessibilityLabel("Transport")
            }
            if transport == "stdio" {
                field("Command", text: $command, placeholder: "npx @modelcontextprotocol/server-filesystem")
            } else {
                field("URL", text: $url, placeholder: "http://127.0.0.1:7801/mcp")
            }

            if let error {
                Text(error)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.ink)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    Task {
                        do {
                            try await app.client.createMCP(
                                name: name,
                                transport: transport,
                                command: command,
                                url: url
                            )
                            app.mcpServers = try await app.client.fetchMCP()
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .controlSize(.large)
                .disabled(!valid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500)
        .background(Theme.canvas)
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(label)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .frame(width: 70, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(Typeface.mono)
                .accessibilityLabel(label)
                .padding(.horizontal, 10)
                .frame(height: Control.md)
                .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.pill))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .strokeBorder(Theme.inputBorder, lineWidth: 1)
                )
        }
    }
}

// MARK: - Artifact

struct ArtifactSheet: View {
    let artifact: ArtifactItem
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mode: ArtifactMode = .preview
    @Namespace private var namespace

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(artifact.name)
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    Text("\(artifact.kind) · \(artifact.language)")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()

                HStack(spacing: 2) {
                    toggle("Preview", .preview)
                    toggle("Code", .code)
                }
                .padding(2)
                .background(Capsule().fill(Theme.pill))

                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(artifact.detail, forType: .string)
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing()

                ChromeIconButton(system: "xmark", size: 22) { dismiss() }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            ScrollView {
                Group {
                    if mode == .preview && artifact.language == "markdown" {
                        MarkdownView(text: artifact.detail)
                    } else {
                        Text(artifact.detail)
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.bodyText)
                            .lineSpacing(Typeface.monoLineSpacing)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(18)
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 680, height: 560)
        .background(Theme.canvas)
    }

    private func toggle(_ title: String, _ value: ArtifactMode) -> some View {
        Button {
            withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) { mode = value }
        } label: {
            Text(title)
                .font(Typeface.micro)
                .foregroundStyle(mode == value ? Theme.ink : Theme.muted)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background {
                    if mode == value {
                        Capsule()
                            .fill(Theme.card)
                            .matchedGeometryEffect(id: "artifactMode", in: namespace)
                    }
                }
        }
        .buttonStyle(.plain)
        .focusRing()
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
}

private enum ArtifactMode { case preview, code }

// MARK: - Quick entry

struct QuickEntryView: View {
    var onSubmit: (String) -> Void
    var onClose: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            AprilSparkleView(active: false, size: 18)
            TextField("Ask APRIL…", text: $text)
                .textFieldStyle(.plain)
                .font(Typeface.prompt)
                .accessibilityLabel("Ask APRIL")
                .focused($focused)
                .onSubmit {
                    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !value.isEmpty else { return }
                    onSubmit(value)
                    text = ""
                }
            Kbd(keys: "↵")
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
        .background(
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(Theme.accent, lineWidth: 0.9)
        )
        .padding(4)
        .onAppear { focused = true }
        .onExitCommand { onClose() }
    }
}

@MainActor
final class QuickEntryPanelController {
    static let shared = QuickEntryPanelController()

    private var panel: QuickEntryPanel?
    private var app: AppState?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    func install(app: AppState) {
        self.app = app
        registerHotKey()
    }

    func toggle() {
        guard app != nil else { return }
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    private func show() {
        guard let app else { return }
        let panel = panel ?? makePanel(app: app)
        self.panel = panel
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(
                NSPoint(
                    x: screen.midX - panel.frame.width / 2,
                    y: screen.minY + screen.height * 0.68
                )
            )
        } else {
            panel.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel(app: AppState) -> QuickEntryPanel {
        let panel = QuickEntryPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 78),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.becomesKeyOnlyIfNeeded = true

        let host = NSHostingView(
            rootView: QuickEntryView(
                onSubmit: { [weak self] text in
                    self?.app?.submit(text)
                    self?.hide()
                    for window in NSApp.windows where !(window is QuickEntryPanel) {
                        window.makeKeyAndOrderFront(nil)
                    }
                },
                onClose: { [weak self] in self?.hide() }
            )
            .environment(app)
        )
        host.frame = NSRect(x: 0, y: 0, width: 620, height: 78)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    private func registerHotKey() {
        let hotKey = EventHotKeyID(signature: OSType(0x4150524C), id: 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKey,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr else { return }
        hotKeyRef = ref

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handler: EventHandlerUPP = { _, event, refcon in
            guard let event, let refcon else { return noErr }
            var received = EventHotKeyID(signature: 0, id: 0)
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &received
            )
            if received.id == 1 {
                let controller = Unmanaged<QuickEntryPanelController>
                    .fromOpaque(refcon)
                    .takeUnretainedValue()
                MainActor.assumeIsolated {
                    controller.toggle()
                }
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
    }
}

final class QuickEntryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
