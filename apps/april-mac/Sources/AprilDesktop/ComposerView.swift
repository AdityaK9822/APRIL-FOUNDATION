import SwiftUI

struct ComposerView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 56
    @State private var modelPickerOpen = false
    @State private var intelligenceOpen = false
    @State private var availableModels: [String] = []
    @State private var modelStatus: String?
    @State private var loadingModel: String? = nil

    private var showSuggestions: Bool {
        app.draft.hasPrefix("/") && !app.draft.contains(" ")
    }

    private var suggestions: [(String, String)] {
        let all = [
            ("/body", "Open Body"),
            ("/learning", "Open Learning"),
            ("/workflows", "Open Workflows"),
            ("/mcp", "Open Tools & MCP"),
            ("/memory", "Open Memory & Persona"),
            ("/code", "Open Code"),
            ("/new", "New session"),
            ("/help", "List local commands")
        ]
        return all.filter { $0.0.hasPrefix(app.draft) }
    }

    var body: some View {
        VStack(spacing: 7) {
            if let queued = app.queuedPrompt {
                queuedBanner(queued)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if !app.attachments.isEmpty {
                attachmentStrip
                    .transition(.opacity)
            }

            if showSuggestions {
                suggestionStrip
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 6) {
                    ZStack(alignment: .topLeading) {
                        if app.draft.isEmpty {
                            Text("Command APRIL across code, workflows, or networked devices…")
                                .font(Typeface.prompt)
                                .foregroundStyle(Theme.muted)
                                .padding(.top, 12)
                                .padding(.leading, 2)
                                .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        }
                        NativePromptTextView(
                            text: Binding(get: { app.draft }, set: { app.draft = $0 }),
                            height: $height,
                            placeholder: "Command APRIL…",
                            onSend: { app.submit() },
                            onQueue: { app.submit() },
                            onEscape: { app.queuedPrompt = nil }
                        )
                        .frame(height: height)
                        .accessibilityLabel("Prompt")
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 12)
                    .padding(.top, 6)
                }

                actionStrip
            }
            .cardSurface(radius: Radius.lg)
            .borderGlow(radius: Radius.lg, active: app.messages.isEmpty)

            HStack(spacing: 8) {
                WorkspaceMenu(height: 28)
                Spacer(minLength: 8)
                Text("Local runtime · device actuation is not wired.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .frame(maxWidth: 740)
        .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: app.queuedPrompt)
        .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: app.attachments.count)
    }

    private func queuedBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("Queued for the next turn")
                .font(Typeface.micro)
                .foregroundStyle(Theme.bodyText)
            Text(text)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button("Edit") { app.editQueued(text) }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing().actionTarget()
            Button {
                app.cancelQueued()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusRing().actionTarget()
            .accessibilityLabel("Cancel queued prompt")
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .cardSurface(radius: Radius.sm, border: Theme.accent.opacity(0.55), lineWidth: 1)
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(app.attachments) { attachment in
                    HStack(spacing: 5) {
                        Image(systemName: attachment.kind.icon)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accent)
                        Text(attachment.name)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Button {
                            app.removeAttachment(attachment)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.muted)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                        .accessibilityLabel("Remove \(attachment.name)")
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(Capsule().fill(Theme.pill))
                    .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    /// Rendered above the composer as a separate panel, never inside the input.
    private var suggestionStrip: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                if suggestions.isEmpty {
                    Text("No local command matches. The prompt will be sent normally.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .padding(9)
                } else {
                    ForEach(suggestions, id: \.0) { command, title in
                        Button {
                            app.submit(command)
                        } label: {
                            HStack(spacing: 8) {
                                Text(command)
                                    .font(Typeface.mono)
                                    .foregroundStyle(Theme.accent)
                                Text(title)
                                    .font(Typeface.micro)
                                    .foregroundStyle(Theme.muted)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                    }
                }
            }
            .padding(.vertical, 3)
        }
        .frame(maxHeight: 190)
        .scrollIndicators(.hidden)
        .cardSurface(radius: Radius.md)
    }

    private var actionStrip: some View {
        HStack(spacing: 7) {
            Menu {
                Button("Attach files…") { app.pickFiles() }
                if !app.devices.isEmpty {
                    Menu("Bind device") {
                        ForEach(app.devices) { device in
                            Button(device.name) { app.attachDevice(device) }
                        }
                    }
                }
                if !app.workflows.isEmpty {
                    Menu("Insert workflow") {
                        ForEach(app.workflows) { workflow in
                            Button(workflow.name) { app.attachWorkflow(workflow) }
                        }
                    }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.bodyText)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Theme.pill)
                    )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Attach a file, a device, or a workflow")
            .accessibilityLabel("Attach a file, device, or workflow")
            .focusRing()

            Button { modelPickerOpen.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "cpu")
                        .font(.system(size: 13))
                    Text("Models")
                        .font(Typeface.micro)
                }
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 8)
                .frame(height: 32)
                .background(Capsule().fill(Theme.pill))
            }
            .buttonStyle(TactileButtonStyle())
            .focusRing()
            .popover(isPresented: $modelPickerOpen) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Models from provider").font(Typeface.uiMedium).foregroundStyle(Theme.ink)
                    if availableModels.isEmpty {
                        Text("No models loaded").font(Typeface.micro).foregroundStyle(Theme.muted)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(availableModels.enumerated()), id: \.element) { index, m in
                                    if index > 0 {
                                        // 1pt, body-ink alpha: the 0.5pt hairline
                                        // vanished on alternating rows at 1x.
                                        Rectangle()
                                            .fill(Theme.bodyText.opacity(0.28))
                                            .frame(height: 1)
                                    }
                                    Button {
                                        Task {
                                            loadingModel = m
                                            modelStatus = "Loading \(m)…"
                                            if let s = try? await app.client.updateLLMSettings(
                                                provider: app.llm.provider,
                                                baseURL: app.llm.baseURL,
                                                model: m,
                                                apiKey: ""
                                            ) {
                                                app.llm = s
                                                modelStatus = "Loaded \(m)"
                                            } else {
                                                modelStatus = "Failed to load \(m)"
                                            }
                                            loadingModel = nil
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Text(m)
                                                .font(Typeface.micro)
                                                .foregroundStyle(app.llm.model == m ? Theme.accent : Theme.bodyText)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Spacer(minLength: 4)
                                            if app.llm.model == m {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundStyle(Theme.accent)
                                            }
                                        }
                                        .padding(.horizontal, 8)
                                        .frame(height: 28)
                                        .contentShape(Rectangle())
                                    }
                                    .disabled(loadingModel != nil)
                                    .buttonStyle(.plain)
                                    .focusRing().actionTarget()
                                    .help(m)
                                }
                            }
                        }
                        .frame(maxHeight: 160)
                    }
                    if let s = modelStatus { Text(s).font(Typeface.micro).foregroundStyle(Theme.muted) }
                    Button("Refresh") {
                        Task { availableModels = (try? await app.client.fetchModels()) ?? [] }
                    }
                }
                .padding(12)
                .frame(width: 280)
            }
            .task { availableModels = (try? await app.client.fetchModels()) ?? [] }

            // Only offered when the model actually has more than one level.
            if app.intelligenceModes.count > 1 {
                Button { intelligenceOpen.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "brain.head.profile")
                            .font(.system(size: 13))
                        Text(app.thinkLevel == "default" ? "Intelligence" : "Intelligence: \(app.thinkLevel)")
                            .font(Typeface.micro)
                    }
                    .foregroundStyle(app.thinkLevel == "default" ? Theme.muted : Theme.accent)
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(Capsule().fill(Theme.pill))
                    .overlay(
                        Capsule().strokeBorder(
                            app.thinkLevel == "default" ? .clear : Theme.accent.opacity(0.55),
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(TactileButtonStyle())
                .focusRing()
                .popover(isPresented: $intelligenceOpen) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Intelligence").font(Typeface.uiMedium).foregroundStyle(Theme.ink)
                        Text("Levels \(app.llm.model.isEmpty ? "this model" : app.llm.model) accepts")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                        ForEach(app.intelligenceModes, id: \.self) { level in
                            Button {
                                app.thinkLevel = level
                                intelligenceOpen = false
                            } label: {
                                HStack {
                                    Text(intelligenceLabel(level)).font(Typeface.micro).foregroundStyle(Theme.bodyText)
                                    Spacer()
                                    if app.thinkLevel == level {
                                        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                                    }
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(app.thinkLevel == level ? Theme.accent.opacity(0.12) : .clear))
                            }
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                        }
                    }
                    .padding(12)
                    .frame(width: 220)
                }
                .help("Set the model's thinking level")
                .accessibilityLabel("Intelligence level")
                .accessibilityValue(app.thinkLevel)
            }

            Spacer(minLength: 4)

            primaryButton
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 11)
        .padding(.top, 7)
    }

    private var primaryButton: some View {
        Button {
            if app.isStreaming {
                if app.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    app.stop()
                } else {
                    app.submit()
                }
            } else {
                app.submit()
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(buttonFill)
                Image(systemName: buttonIcon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(buttonForeground)
                    .contentTransition(.opacity)
            }
            .frame(width: 36, height: 36)
            .opacity(isDisabled ? 0.5 : 1)
        }
        .buttonStyle(TactileButtonStyle())
        .disabled(isDisabled)
        .help(buttonHelp)
        .accessibilityLabel(buttonHelp)
    }

    private var isDisabled: Bool {
        !app.isStreaming && app.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasDraft: Bool {
        !app.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var buttonFill: AnyShapeStyle {
        if app.isStreaming && !hasDraft {
            return AnyShapeStyle(Theme.accent.opacity(0.14))
        }
        if app.isStreaming {
            return AnyShapeStyle(Theme.accent)
        }
        return AnyShapeStyle(Theme.accent)
    }

    private var buttonIcon: String {
        if app.isStreaming {
            return hasDraft ? "arrow.turn.down.right" : "stop.fill"
        }
        return "arrow.up"
    }

    private var buttonForeground: Color {
        if app.isStreaming && !hasDraft {
            return Theme.accent
        }
        return Theme.onAccent
    }

    private var buttonHelp: String {
        if app.isStreaming {
            return hasDraft ? "Queue for the next turn" : "Stop reading this turn"
        }
        return "Send  ⏎"
    }

    /// Provider ids stay as the provider spells them; the two sentinels read as words.
    private func intelligenceLabel(_ level: String) -> String {
        switch level {
        case "default": return "Default"
        case "off": return "Off"
        case "on": return "On"
        default: return level
        }
    }
}
