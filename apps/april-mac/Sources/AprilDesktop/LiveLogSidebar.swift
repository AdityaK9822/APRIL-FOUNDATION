import SwiftUI

/// Docked right sidebar: everything the runtime put on the bus this session.
/// Collapsed by default; the dock's info button and ⌘I toggle it.
struct LiveLogSidebar: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Sidebar(edge: .trailing, width: 300) {
            HStack(spacing: 7) {
                StatusDot(
                    color: app.runtime.isLive ? Theme.accent : Theme.muted,
                    pulsing: app.runtime.isLive,
                    size: 5
                )
                MicroLabel(text: "Live log")
                Spacer()
                Text("\(app.logs.count)")
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.muted)
                ChromeIconButton(system: "xmark", help: "Hide live logs", size: 24) {
                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) {
                        app.logsOpen = false
                    }
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(height: 42)
        } content: {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if app.logs.isEmpty {
                            EmptyState(
                                icon: "list.bullet.rectangle",
                                title: "Nothing on the bus",
                                detail: app.runtime.isLive
                                    ? "Send a turn and events land here."
                                    : "Demo events. Connect the FastAPI front door for the real bus."
                            )
                        }
                        ForEach(app.logs) { event in
                            row(event).id(event.id)
                        }
                    }
                    .padding(12)
                }
                .onChange(of: app.logs.count) { _, _ in
                    guard let last = app.logs.last else { return }
                    withAnimation(Motion.fade) { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        } footer: {
            VStack(spacing: 0) {
                Separator()
                HStack(spacing: 10) {
                    Text(app.sessionID)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text("\(app.usage.total) tok")
                    Text(String(format: "$%.4f", app.usage.cost))
                }
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 12)
                .frame(height: 30)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Live logs")
    }

    private func row(_ event: RunEvent) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Text(event.date.formatted(date: .omitted, time: .standard))
                .font(Typeface.mono)
                .foregroundStyle(Theme.muted)
                .fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                Text(event.type)
                    .font(Typeface.metaStrong)
                    .foregroundStyle(tint(event.type))
                Text(event.message)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.bodyText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tint(_ type: String) -> Color {
        switch type {
        case "error": Theme.ink
        case "tool_call.start", "tool_call.output", "tool_call.done": Theme.accent
        default: Theme.bodyText
        }
    }
}
