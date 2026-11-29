import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - ⌘K palette

struct PaletteOverlay: View {
    @Environment(AppState.self) private var app
    @State private var query = ""
    @State private var filter: PaletteFilter = .all
    @State private var hoveringItem: PaletteItem.ID?
    @State private var selectedIndex = 0
    @FocusState private var focused: Bool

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

    private var selectedItem: PaletteItem? {
        results.indices.contains(selectedIndex) ? results[selectedIndex] : results.first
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
                            if let item = selectedItem { app.activate(item) }
                        }
                        .onKeyPress(.downArrow) {
                            guard !results.isEmpty else { return .ignored }
                            selectedIndex = min(selectedIndex + 1, results.count - 1)
                            return .handled
                        }
                        .onKeyPress(.upArrow) {
                            guard !results.isEmpty else { return .ignored }
                            selectedIndex = max(selectedIndex - 1, 0)
                            return .handled
                        }
                    Kbd(keys: "esc")
                }
                .padding(.horizontal, 16)
                .frame(height: 56)

                Separator()

                HStack {
                    Tabs(
                        selection: $filter,
                        options: PaletteFilter.allCases.map { ($0, $0.rawValue) }
                    )
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                Separator()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if results.isEmpty {
                                Text("Nothing matches.")
                                    .font(Typeface.micro)
                                    .foregroundStyle(Theme.muted)
                                    .padding(18)
                            } else {
                                ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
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
                                        .background(
                                            hoveringItem == item.id
                                                ? Theme.hover.opacity(0.6)
                                                : (selectedIndex == index ? Theme.accent.opacity(0.08) : .clear)
                                        )
                                        .overlay(alignment: .leading) {
                                            if selectedIndex == index {
                                                Capsule()
                                                    .fill(Theme.accent)
                                                    .frame(width: 2)
                                                    .padding(.vertical, 8)
                                                    .padding(.leading, 3)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .focusRing().actionTarget()
                                    .onHover { inside in
                                        hoveringItem = inside ? item.id : nil
                                        if inside { selectedIndex = index }
                                    }
                                    .animation(Motion.fade, value: hoveringItem)
                                    .accessibilityLabel("\(item.title), \(label(for: item.kind))")
                                    .accessibilityAddTraits(selectedIndex == index ? .isSelected : [])
                                    .id(item.id)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 360)
                    .scrollIndicators(.hidden)
                    .onChange(of: selectedIndex) { _, index in
                        guard results.indices.contains(index) else { return }
                        proxy.scrollTo(results[index].id, anchor: .center)
                    }
                }
            }
            .frame(width: 640)
            .glassSurface(radius: Radius.lg, material: .popover, castsShadow: true)
            .accessibilityAddTraits(.isModal)
            .onAppear {
                focused = true
                selectedIndex = 0
            }
            .onChange(of: query) { _, _ in selectedIndex = 0 }
            .onChange(of: filter) { _, _ in selectedIndex = 0 }
            .onChange(of: results.count) { _, count in
                selectedIndex = min(selectedIndex, max(0, count - 1))
            }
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

// MARK: - Settings

struct ConfigSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var portText = ""
    @State private var provider = "openrouter"
    @State private var baseURL = ""
    @State private var model = ""
    @State private var apiKey = ""
    @State private var saveNote: String?
    @State private var saving = false

    private let providers = [
        ProviderOption(id: "openrouter", name: "OpenRouter", host: "openrouter.ai", icon: "network"),
        ProviderOption(id: "ollama", name: "Ollama", host: "localhost:11434", icon: "desktopcomputer"),
        ProviderOption(id: "openai", name: "OpenAI", host: "api.openai.com", icon: "sparkles"),
        ProviderOption(id: "custom", name: "Custom", host: "custom endpoint", icon: "slider.horizontal.3"),
    ]

    private var dirty: Bool {
        provider != presetName(app.llm)
            || baseURL != app.llm.baseURL
            || model != app.llm.model
            || !apiKey.isEmpty
    }

    private var urlValid: Bool {
        baseURL.hasPrefix("http://") || baseURL.hasPrefix("https://")
    }

    private var canSave: Bool {
        app.runtime.isLive
            && dirty
            && urlValid
            && !model.trimmingCharacters(in: .whitespaces).isEmpty
            && !saving
    }

    private var validPort: Bool {
        guard let port = Int(portText) else { return false }
        return (1...65535).contains(port)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    runtimeCard
                    providerCard
                    learningCard
                    appearanceCard
                    privacyNote
                }
                .padding(24)
            }
            .scrollIndicators(.hidden)
            footer
        }
        .frame(width: 620, height: 690)
        .background(GlassWindowBackground())
        .onAppear {
            portText = String(app.client.port)
            baseURL = app.llm.baseURL
            model = app.llm.model
            provider = presetName(app.llm)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Settings")
                    .font(Typeface.assistantHeading)
                    .foregroundStyle(Theme.ink)
                Text("Runtime bridge, model provider, appearance")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            HStack(spacing: 6) {
                StatusDot(
                    color: app.runtime.isLive ? Theme.accent : Theme.muted
                )
                Text(app.runtime.isLive ? "Live" : "Demo")
                    .font(Typeface.micro)
                    .foregroundStyle(app.runtime.isLive ? Theme.accent : Theme.muted)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Capsule().fill(Theme.pill))
            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .hairlineBottom()
    }

    // MARK: Runtime

    private var runtimeCard: some View {
        SettingsCard(
            title: "Runtime bridge",
            description: "The app probes /healthz on launch and after Reconnect. It never starts the server itself."
        ) {
            SettingsField(label: "FastAPI port") {
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        Text("127.0.0.1:")
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.muted)
                            .padding(.leading, 12)
                        TextField("8000", text: $portText)
                            .textFieldStyle(.plain)
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.ink)
                            .accessibilityLabel("API port")
                            .padding(.horizontal, 6)
                    }
                    .fieldStyle()
                    .frame(width: 178)
                    AprilButton(
                        variant: .outline,
                        size: .md,
                        title: "Reconnect",
                        isDisabled: !validPort
                    ) {
                        guard let port = Int(portText), (1...65535).contains(port) else { return }
                        app.client.port = port
                        app.endpoint = "127.0.0.1:\(port)"
                        Task { await app.reconnect() }
                    }
                    Spacer()
                }
            }

            SettingsField(
                label: "Start the front door",
                hint: "Run from the repo root, then hit Reconnect."
            ) {
                HStack(spacing: 10) {
                    Text("python3 -m april.cli.main --api")
                        .font(Typeface.mono)
                        .foregroundStyle(Theme.bodyText)
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        app.copy("python3 -m april.cli.main --api")
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactileButtonStyle())
                    .focusRing().actionTarget()
                    .help("Copy command")
                    .accessibilityLabel("Copy start command")
                }
                .padding(.horizontal, 12)
                .frame(height: Control.md)
                .cardSurface(fill: Theme.pill)
            }
        }
    }

    // MARK: Provider

    private var providerCard: some View {
        SettingsCard(
            title: "Model provider",
            description: "Saved to .env and swapped in place. The next message uses it — no restart."
        ) {
            MicroLabel(text: "Provider")
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                spacing: 10
            ) {
                ForEach(providers) { option in
                    ProviderTile(option: option, selected: provider == option.id) {
                        provider = option.id
                        applyPreset(option.id)
                        saveNote = nil
                    }
                }
            }
            .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: provider)

            SettingsField(
                label: "Base URL",
                hint: urlValid ? nil : "Must start with http:// or https://."
            ) {
                TextField("https://openrouter.ai/api/v1", text: $baseURL)
                    .textFieldStyle(.plain)
                    .font(Typeface.mono)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Provider base URL")
                    .fieldStyle()
            }

            SettingsField(label: "Model", hint: "The model id the provider expects.") {
                TextField("provider/model-id", text: $model)
                    .textFieldStyle(.plain)
                    .font(Typeface.mono)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Model")
                    .fieldStyle()
            }

            SettingsField(
                label: "API key",
                hint: app.llm.keySet
                    ? "A key is stored. Leave this blank to keep it."
                    : "Stored in .env; never shown again."
            ) {
                HStack(spacing: 8) {
                    SecureField("sk-…", text: $apiKey)
                        .textFieldStyle(.plain)
                        .font(Typeface.mono)
                        .foregroundStyle(Theme.ink)
                        .accessibilityLabel("API key")
                        .fieldStyle()
                    if app.llm.keySet {
                        Badge(text: "key set", variant: .primary)
                    }
                }
            }

            HStack(spacing: 10) {
                AprilButton(
                    variant: .primary,
                    size: .md,
                    title: saving ? "Saving…" : "Save provider",
                    isDisabled: !canSave
                ) {
                    save()
                }
                if let saveNote, saveNote.hasPrefix("Could not") {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 12, weight: .medium))
                        Text(saveNote)
                            .font(Typeface.micro)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Theme.bodyText)
                } else if dirty {
                    Text("Unsaved changes")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                } else if let saveNote {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 12, weight: .medium))
                        Text(saveNote)
                            .font(Typeface.micro)
                    }
                    .foregroundStyle(Theme.bodyText)
                }
                Spacer()
            }
            .padding(.top, 2)
        }
    }

    // MARK: Learning

    private var learningCard: some View {
        SettingsCard(
            title: "Learning",
            description: "Selected chats learn only when you send them (right-click a session). The toggle lets admitted turns learn in the background."
        ) {
            HStack {
                Toggle(
                    "Passive learning",
                    isOn: Binding(
                        get: { app.passiveLearning },
                        set: { (value: Bool) in app.setPassiveLearning(value) }
                    )
                )
                .toggleStyle(.switch)
                .accessibilityLabel("Passive learning")
                Spacer()
            }
        }
    }

    // MARK: Appearance

    private var appearanceCard: some View {
        SettingsCard(
            title: "Appearance",
            description: "Applies immediately and persists across launches."
        ) {
            Tabs(
                selection: Binding(
                    get: { app.themeMode },
                    set: { app.setTheme($0) }
                ),
                options: ThemeMode.allCases.map { ($0, $0.label) }
            )
            .frame(maxWidth: 240, alignment: .leading)
            .accessibilityLabel("Appearance")
        }
    }

    private var privacyNote: some View {
        Callout(
            icon: "lock",
            title: "Local only",
            detail: "The key travels only to 127.0.0.1 and is written to the runtime's .env. The app never displays it back.",
            fill: Theme.card.opacity(0.55)
        )
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Text(
                app.runtime.isLive
                    ? "Connected to \(app.endpoint)"
                    : "No runtime on \(app.endpoint) — demo data"
            )
            .font(Typeface.micro)
            .foregroundStyle(Theme.muted)
            Spacer()
            AprilButton(variant: .outline, size: .md, title: "Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(Theme.card.opacity(0.6))
        .overlay(alignment: .top) {
            Separator()
        }
    }

    // MARK: Actions

    private func applyPreset(_ preset: String) {
        switch preset {
        case "openrouter": baseURL = "https://openrouter.ai/api/v1"
        case "ollama": baseURL = "http://localhost:11434/v1"
        case "openai": baseURL = "https://api.openai.com/v1"
        default: break
        }
    }

    private func presetName(_ settings: LLMSettings) -> String {
        if settings.baseURL.contains("openrouter.ai") { return "openrouter" }
        if settings.provider == "ollama" { return "ollama" }
        if settings.baseURL.contains("api.openai.com") { return "openai" }
        return "custom"
    }

    private func save() {
        saving = true
        saveNote = nil
        Task {
            let error = await app.saveLLM(
                provider: provider == "ollama" ? "ollama" : "openai",
                baseURL: baseURL,
                model: model,
                apiKey: apiKey
            )
            saving = false
            if let error {
                saveNote = error
            } else {
                saveNote = "Saved. The next message uses this model."
                apiKey = ""
                provider = presetName(app.llm)
                baseURL = app.llm.baseURL
                model = app.llm.model
            }
        }
    }
}

// MARK: - Settings primitives (shadcn Card + Field)

private struct SettingsCard<Content: View>: View {
    let title: String
    let description: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        Card(radius: Radius.lg, fill: Theme.card.opacity(0.58)) {
            CardHeader(
                title: title,
                description: description
            )
            Separator()
            CardContent(spacing: 14) {
                content()
            }
        }
    }
}

private struct SettingsField<Content: View>: View {
    let label: String
    var hint: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Typeface.uiMedium)
                .foregroundStyle(Theme.ink)
            content()
            if let hint {
                Text(hint)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ProviderOption: Identifiable {
    let id: String
    let name: String
    let host: String
    let icon: String
}

private struct ProviderTile: View {
    let option: ProviderOption
    let selected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: option.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected ? Theme.accent : Theme.muted)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(selected ? Theme.accentSoft : Theme.pill)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.name)
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    Text(option.host)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? Theme.accent : Theme.hairline)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .cardSurface(
                fill: selected
                    ? Theme.accentSoft
                    : (hovering ? Theme.hover.opacity(0.8) : Theme.card.opacity(0.55)),
                border: selected ? Theme.accent : Theme.hairline,
                lineWidth: selected ? 1.5 : 0.75
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .focusRing().actionTarget()
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .accessibilityLabel("\(option.name), \(option.host)")
        .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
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
                Tabs(
                    selection: $transport,
                    options: [("stdio", "stdio"), ("http", "http")]
                )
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
        .background(GlassWindowBackground())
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
                .fieldStyle()
        }
    }
}

// MARK: - Artifact

struct ArtifactSheet: View {
    let artifact: ArtifactItem
    @Environment(\.dismiss) private var dismiss
    @State private var mode: ArtifactMode = .preview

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

                Tabs(selection: $mode, options: [(.preview, "Preview"), (.code, "Code")])

                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(artifact.detail, forType: .string)
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing().actionTarget()

                ChromeIconButton(system: "xmark", size: 22) { dismiss() }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            Separator()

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
        .background(GlassWindowBackground())
    }

}

private enum ArtifactMode: Hashable { case preview, code }

// MARK: - Quick entry

struct QuickEntryView: View {
    var onSubmit: (String) -> Void
    var onClose: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            LogoMark(size: 24)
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
        .glassSurface(
            radius: Radius.lg,
            material: .hudWindow,
            blendingMode: .behindWindow,
            castsShadow: true
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.8), lineWidth: 0.9)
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

// MARK: - Skills browse

struct SkillsBrowseSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [SkillItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return app.skills }
        return app.skills.filter { $0.name.lowercased().contains(q) || $0.description.lowercased().contains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Browse skills")
                .font(Typeface.assistantHeading)
                .foregroundStyle(Theme.ink)
            TextField("Search", text: $query)
                .textFieldStyle(.plain)
                .font(Typeface.mono)
                .accessibilityLabel("Search skills")
                .fieldStyle()

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(filtered) { skill in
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
                                .lineLimit(3)
                        }
                        .padding(.vertical, 6)
                        if skill.id != filtered.last?.id {
                            Separator(color: Theme.hairline.opacity(0.6))
                        }
                    }
                }
            }
            .frame(minHeight: 240, maxHeight: 420)

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .background(Theme.canvas)
    }
}
