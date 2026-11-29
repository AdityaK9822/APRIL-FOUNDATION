import AppKit
import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if app.messages.isEmpty {
                NewChatLanding()
            } else {
                VStack(spacing: 0) {
                    ChatCanvasView()
                    ComposerView()
                        .padding(.horizontal, 24)
                        .padding(.top, 6)
                        .padding(.bottom, 13)
                }
            }
        }
        .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: app.messages.isEmpty)
    }
}

struct ChatCanvasView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var atBottom = true

    var body: some View {
        transcript
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transcript: some View {
        GeometryReader { outer in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        ForEach(app.messages) { message in
                            MessageView(message: message)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: BottomKey.self,
                                        value: geo.frame(in: .named("chat")).maxY
                                    )
                                }
                            )
                    }
                    .frame(maxWidth: 740)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.top, 36)
                    .padding(.bottom, 8)
                }
                .coordinateSpace(name: "chat")
                .scrollIndicators(.hidden)
                .onPreferenceChange(BottomKey.self) { value in
                    atBottom = value < outer.size.height + 80
                }
                .onChange(of: app.messages.last?.text) {
                    guard atBottom else { return }
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .onChange(of: app.messages.count) {
                    withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
                .onChange(of: app.activeSessionID) {
                    DispatchQueue.main.async {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !atBottom {
                        Button {
                            withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) {
                                proxy.scrollTo("bottom", anchor: .bottom)
                            }
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.bodyText)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Theme.card))
                                .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.75))
                                .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                        }
                        .buttonStyle(TactileButtonStyle())
                        .accessibilityLabel("Scroll to latest message")
                        .padding(.trailing, 18)
                        .padding(.bottom, 10)
                    }
                }
            }
        }
    }
}

private struct BottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - One message

struct MessageView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let message: ChatMessage

    var body: some View {
        Group {
            if message.role == .user {
                userRow
            } else {
                assistantRow
            }
        }
    }

    private var userRow: some View {
        HStack(alignment: .bottom, spacing: 10) {
            Spacer(minLength: 60)
            VStack(alignment: .trailing, spacing: 7) {
                Text(message.text)
                    .font(Typeface.prompt)
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .cardSurface(radius: Radius.lg, fill: Theme.pill, lineWidth: 0.6)

                if !message.attachments.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(message.attachments) { attachment in
                            HStack(spacing: 4) {
                                Image(systemName: attachment.kind.icon)
                                    .font(.system(size: 12))
                                Text(attachment.name)
                                    .font(Typeface.micro)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Theme.bodyText)
                            .padding(.horizontal, 7)
                            .frame(height: 24)
                            .background(Capsule().fill(Theme.pill))
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button("Copy") { app.copy(message.text) }
                        .focusRing().actionTarget()
                    Text(Self.time(message.date))
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .buttonStyle(.plain)
            }
        }
    }

    private var assistantRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !message.steps.isEmpty && !message.isStreaming {
                TurnTrace(steps: message.steps, started: message.date)
            }

            if message.text.isEmpty {
                if message.isStreaming {
                    HStack(spacing: 8) {
                        PhaseDots()
                        Text(message.phase.isEmpty ? "Working…" : message.phase)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                        Spacer(minLength: 2)
                        ElapsedLabel(since: message.date)
                    }
                }
            } else {
                MarkdownView(text: message.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !message.activities.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220), spacing: 8)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(message.activities) { activity in
                        ActivityPill(activity: activity)
                            .transition(.opacity)
                    }
                }
                .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: message.activities.count)
            }

            if let blocked = message.blocked {
                BlockedCard(block: blocked, messageID: message.id)
            }

            ForEach(message.artifacts) { artifact in
                ArtifactCard(artifact: artifact)
            }

            if message.interrupted {
                Text("Client stopped reading this turn. The runtime may have finished it and stored the reply.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            if !message.isStreaming {
                HStack(spacing: 12) {
                    Button("Copy") { app.copy(message.text) }
                        .disabled(message.text.isEmpty)
                        .focusRing().actionTarget()
                    Button("Retry") { app.retry(assistantID: message.id) }
                        .focusRing().actionTarget()
                    Text(Self.time(message.date))
                    Spacer()
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }
}

// MARK: - Turn phases

/// Three dots, the current one lit; the only motion while a turn runs.
private struct PhaseDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let lit = reduceMotion ? 0 : Int(timeline.date.timeIntervalSinceReferenceDate) % 3
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(index == lit ? Theme.accent : Theme.muted.opacity(0.35))
                        .frame(width: 4, height: 4)
                }
            }
        }
        .frame(width: 18, alignment: .leading)
        .accessibilityLabel("Working")
    }
}

private struct ElapsedLabel: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { context in
            Text("\(Int(max(0, context.date.timeIntervalSince(since))))s")
                .font(Typeface.mono)
                .foregroundStyle(Theme.muted)
        }
    }
}

/// The real steps the turn took; expands into them, no invented stage names.
private struct TurnTrace: View {
    let steps: [TurnStep]
    let started: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    private var seconds: Double {
        max(0.1, (steps.last?.date ?? started).timeIntervalSince(started))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button {
                withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 11, weight: .medium))
                    Text("Worked for \(String(format: "%.1f", seconds))s · \(steps.count) step\(steps.count == 1 ? "" : "s")")
                        .font(Typeface.micro)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .foregroundStyle(Theme.muted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusRing().actionTarget()

            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(steps) { step in
                        HStack(alignment: .top, spacing: 8) {
                            Text(step.date.formatted(date: .omitted, time: .standard))
                                .font(Typeface.mono)
                                .foregroundStyle(Theme.muted)
                                .fixedSize()
                            VStack(alignment: .leading, spacing: 1) {
                                Text(step.title)
                                    .font(Typeface.micro)
                                    .foregroundStyle(Theme.bodyText)
                                if !step.detail.isEmpty {
                                    Text(step.detail)
                                        .font(Typeface.micro)
                                        .foregroundStyle(Theme.muted)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                }
                .padding(.leading, 2)
            }
        }
        .padding(.leading, 2)
    }
}

// MARK: - Tool activity

private struct ActivityPill: View {
    let activity: ToolActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    private var color: Color {
        switch activity.status {
        case .running: Theme.accent
        case .ok: Theme.muted
        case .failed: Theme.ink
        case .blocked: Theme.ink
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(color)
                    Text(activity.name)
                        .font(Typeface.metaMedium)
                        .foregroundStyle(Theme.bodyText)
                        .lineLimit(1)
                    if activity.status == .running {
                        Text("running")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    } else if activity.status != .ok || activity.duration > 0 {
                        Text(activity.status == .ok ? duration : "failed")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .cardSurface(fill: Theme.pill.opacity(0.7), lineWidth: 0.5)
            }
            .buttonStyle(.plain)
            .focusRing().actionTarget()

            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    if !activity.summary.isEmpty {
                        Text(activity.summary)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(4)
                    }
                    if !activity.result.isEmpty {
                        Text(activity.result)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(8)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(fill: Theme.canvas, border: .clear, lineWidth: 0)
            }
        }
    }

    private var duration: String {
        activity.duration > 0 ? String(format: "%.1fs", activity.duration) : "ok"
    }

    private var icon: String {
        if activity.name.contains("mcp") { return "puzzlepiece.extension" }
        if activity.name.contains("read") { return "doc.text" }
        if activity.name.contains("shell") { return "terminal" }
        if activity.name.contains("error") { return "exclamationmark.triangle" }
        return "wrench.and.screwdriver"
    }
}

// MARK: - Blocked gate

private struct BlockedCard: View {
    @Environment(AppState.self) private var app
    let block: BlockInfo
    let messageID: UUID

    var body: some View {
        Card(border: Theme.ink.opacity(0.6), lineWidth: 1) {
            CardHeader(
                title: "Persona gate · blocked",
                icon: "shield.lefthalf.filled"
            )

            Text(block.command)
                .font(Typeface.mono)
                .foregroundStyle(Theme.bodyText)
                .lineLimit(2)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(fill: Theme.pill, border: .clear, lineWidth: 0)

            Text(block.reason)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)

            CardFooter {
                if block.recoverable {
                    AprilButton(
                        variant: .outline,
                        size: .xs,
                        title: "Re-send with \u{60}# user approved\u{60}"
                    ) {
                        app.approveBlocked(block, messageID: messageID)
                    }
                }
                Button("Dismiss") {
                    app.dismissBlocked(messageID: messageID)
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .buttonStyle(.plain)
                .focusRing().actionTarget()
                Spacer()
            }

            Text("This is a deterministic runtime gate, not a UI toggle. Physical actuation is not exposed.")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - Artifacts

private struct ArtifactCard: View {
    @Environment(AppState.self) private var app
    let artifact: ArtifactItem
    @State private var hovering = false

    var body: some View {
        Button {
            app.selectedArtifact = artifact
        } label: {
            Card(padding: 10, spacing: 0, isHovering: hovering) {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .fill(Theme.accent.opacity(0.10))
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artifact.name)
                            .font(Typeface.uiMedium)
                            .foregroundStyle(Theme.ink)
                        Text("\(artifact.kind) · \(artifact.language)")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text("Open")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: 360, alignment: .leading)
        }
        .buttonStyle(TactileButtonStyle())
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
    }
}

// MARK: - Markdown

struct MarkdownView: View {
    let text: String
    /// Paragraph measure in points; nil fills the container.
    var measure: CGFloat? = 660

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Self.blocks(from: text)) { block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MDBlock) -> some View {
        switch block.kind {
        case .heading(let level, let value):
            Text(Self.inline(value))
                .font(level <= 1 ? Typeface.assistantHeading : (level == 2 ? Typeface.assistantSubheading : Typeface.h3))
                .foregroundStyle(Theme.ink)
                .lineSpacing(3)
                .padding(.top, level <= 1 ? 4 : 1)
                .textSelection(.enabled)
        case .paragraph(let value):
            Text(Self.inline(value))
                .font(Typeface.prose)
                .foregroundStyle(Theme.bodyText)
                .lineSpacing(Typeface.proseLineSpacing)
                .textSelection(.enabled)
                .frame(maxWidth: measure, alignment: .leading)
        case .code(let language, let value):
            CodeBlock(language: language, code: value)
        case .bullets(let items), .numbered(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(block.kind.isNumbered ? "\(index + 1)." : "•")
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.muted)
                        Text(Self.inline(item))
                            .font(Typeface.prose)
                            .foregroundStyle(Theme.bodyText)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, 2)
            .frame(maxWidth: measure, alignment: .leading)
        case .quote(let value):
            HStack(alignment: .top, spacing: 10) {
                Capsule().fill(Theme.accent).frame(width: 2)
                Text(Self.inline(value))
                    .font(Typeface.prose)
                    .foregroundStyle(Theme.muted)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: measure, alignment: .leading)
            }
        case .table(let header, let rows):
            TableBlock(header: header, rows: rows)
        case .rule:
            Separator().padding(.vertical, 2)
        }
    }

    static func inline(_ source: String) -> AttributedString {
        var attributed = (try? AttributedString(
            markdown: source,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(source)

        let runs = attributed.runs.compactMap { run -> (Range<AttributedString.Index>, InlinePresentationIntent, URL?)? in
            guard let intent = run.inlinePresentationIntent else {
                return run.link == nil ? nil : (run.range, [], run.link)
            }
            return (run.range, intent, run.link)
        }
        for (range, intent, link) in runs {
            if intent.contains(.code) {
                attributed[range].font = .system(size: 12.5, design: .monospaced)
                attributed[range].backgroundColor = Theme.pill
            }
            if link != nil {
                attributed[range].foregroundColor = Theme.accent
            }
        }
        return attributed
    }

    private static func blocks(from text: String) -> [MDBlock] {
        var blocks: [MDBlock] = []
        let lines = text.components(separatedBy: .newlines)
        var index = 0

        func push(_ kind: MDBlock.Kind) {
            blocks.append(MDBlock(id: blocks.count, kind: kind))
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                index += 1
                push(.code(language, code.joined(separator: "\n")))
                continue
            }

            if trimmed.hasPrefix("### ") {
                push(.heading(3, String(trimmed.dropFirst(4))))
                index += 1
                continue
            }
            if trimmed.hasPrefix("## ") {
                push(.heading(2, String(trimmed.dropFirst(3))))
                index += 1
                continue
            }
            if trimmed.hasPrefix("# ") {
                push(.heading(1, String(trimmed.dropFirst(2))))
                index += 1
                continue
            }

            if trimmed == "---" || trimmed == "***" {
                push(.rule)
                index += 1
                continue
            }

            if trimmed.hasPrefix("|") {
                var rows: [[String]] = []
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    rows.append(tableCells(lines[index]))
                    index += 1
                }
                if rows.count >= 2 {
                    let header = rows[0]
                    let body = rows.dropFirst().filter { row in
                        !row.allSatisfy { cell in
                            let value = cell.trimmingCharacters(in: .whitespaces)
                            return value.allSatisfy { $0 == "-" || $0 == ":" } && !value.isEmpty
                        }
                    }
                    push(.table(header, Array(body)))
                }
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                var items: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix("- ") || candidate.hasPrefix("* ") || candidate.hasPrefix("• ") else { break }
                    items.append(String(candidate.dropFirst(2)))
                    index += 1
                }
                push(.bullets(items))
                continue
            }

            if let _ = trimmed.range(of: #"^\d+\.\s"#, options: .regularExpression) {
                var items: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard let match = candidate.range(of: #"^\d+\.\s"#, options: .regularExpression) else { break }
                    items.append(String(candidate[match.upperBound...]))
                    index += 1
                }
                push(.numbered(items))
                continue
            }

            if trimmed.hasPrefix("> ") {
                var quote: [String] = []
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("> ") {
                    quote.append(String(lines[index].trimmingCharacters(in: .whitespaces).dropFirst(2)))
                    index += 1
                }
                push(.quote(quote.joined(separator: " ")))
                continue
            }

            if trimmed.isEmpty {
                index += 1
                continue
            }

            var paragraph: [String] = []
            while index < lines.count {
                let candidate = lines[index]
                let value = candidate.trimmingCharacters(in: .whitespaces)
                if value.isEmpty || value.hasPrefix("```") || value.hasPrefix("#") || value.hasPrefix("|")
                    || value.hasPrefix("- ") || value.hasPrefix("* ") || value.hasPrefix("> ")
                    || value == "---" || value == "***"
                    || value.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil {
                    break
                }
                paragraph.append(value)
                index += 1
            }
            if !paragraph.isEmpty {
                push(.paragraph(paragraph.joined(separator: " ")))
            } else {
                index += 1
            }
        }
        return blocks
    }

    private static func tableCells(_ line: String) -> [String] {
        var value = line.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("|") { value.removeFirst() }
        if value.hasSuffix("|") { value.removeLast() }
        return value.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

private struct MDBlock: Identifiable {
    enum Kind {
        case heading(Int, String)
        case paragraph(String)
        case code(String, String)
        case bullets([String])
        case numbered([String])
        case quote(String)
        case table([String], [[String]])
        case rule

        var isNumbered: Bool {
            if case .numbered = self { return true }
            return false
        }
    }

    var id: Int
    var kind: Kind
}

private struct CodeBlock: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        Card(padding: 0, spacing: 0, fill: Theme.pill.opacity(0.55), border: Theme.hairline, lineWidth: 0.6) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(Typeface.metaMedium)
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .buttonStyle(.plain)
                .focusRing().actionTarget()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Separator()

            ScrollView(.horizontal) {
                Text(code)
                    .font(Typeface.mono)
                    .foregroundStyle(Theme.bodyText)
                    .lineSpacing(Typeface.monoLineSpacing)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct TableBlock: View {
    let header: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                        Text(MarkdownView.inline(cell))
                            .font(Typeface.uiMedium)
                            .foregroundStyle(Theme.ink)
                            .padding(.vertical, 8)
                    }
                }
                Rectangle().fill(Theme.hairline).frame(height: 0.5).gridCellUnsizedAxes(.horizontal)
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(MarkdownView.inline(cell))
                                .font(Typeface.ui)
                                .foregroundStyle(Theme.bodyText)
                                .padding(.vertical, 8)
                        }
                    }
                    if index < rows.count - 1 {
                        Rectangle().fill(Theme.hairline.opacity(0.6)).frame(height: 0.5).gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .cardSurface(lineWidth: 0.6)
    }
}


// MARK: - Debug self-check

extension MarkdownView {
    /// One assert-based check, run on debug launch. Keeps the block parser
    /// honest without adding a test target to the executable package.
    static func selfCheck() {
        let sample = """
        # Title

        A **bold** line with `code`.

        ```json
        {"a": 1}
        ```

        | A | B |
        | --- | --- |
        | 1 | 2 |

        - one
        - two
        """
        let parsed = blocks(from: sample)
        assert(parsed.count == 5, "markdown block count: \(parsed.count)")
        if case .heading(1, "Title") = parsed[0].kind {} else {
            assertionFailure("heading block missing")
        }
        if case .code("json", _) = parsed[2].kind {} else {
            assertionFailure("code block missing")
        }
        if case .table(let header, let rows) = parsed[3].kind {
            assert(header == ["A", "B"], "table header: \(header)")
            assert(rows.count == 1, "table rows: \(rows.count)")
        } else {
            assertionFailure("table block missing")
        }
        if case .bullets(let items) = parsed[4].kind {
            assert(items == ["one", "two"], "bullets: \(items)")
        } else {
            assertionFailure("bullets block missing")
        }
    }
}
