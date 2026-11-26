import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var app
    @State private var hoveringNew = false

    private var groups: [(String, [ChatSession])] {
        let order = ["Today", "Yesterday", "Previous 7 days", "Older"]
        var buckets: [String: [ChatSession]] = [:]
        for session in app.sessions where !session.pinned {
            buckets[groupName(session.date), default: []].append(session)
        }
        return order.compactMap { name in
            guard let rows = buckets[name], !rows.isEmpty else { return nil }
            return (name, rows.sorted { $0.date > $1.date })
        }
    }

    private var pinnedSessions: [ChatSession] {
        app.sessions.filter(\.pinned).sorted { $0.date > $1.date }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Button {
                    Task { await app.newSession() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        Text("New session")
                            .font(Typeface.uiMedium)
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Kbd(keys: "⌘N")
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(hoveringNew ? Theme.hover : Theme.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 0.75)
                    )
                }
                .buttonStyle(TactileButtonStyle())
                .onHover { hoveringNew = $0 }

                Button {
                    app.paletteOpen = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .medium))
                        Text("Quick search")
                            .font(Typeface.ui)
                        Spacer()
                        Kbd(keys: "⌘K")
                    }
                    .foregroundStyle(Theme.bodyText)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                }
                .buttonStyle(TactileButtonStyle())
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !pinnedSessions.isEmpty {
                        MicroLabel(text: "Pinned")
                            .padding(.horizontal, 12)
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                        ForEach(pinnedSessions) { session in
                            SessionRow(session: session)
                        }
                    }

                    ForEach(groups, id: \.0) { group in
                        MicroLabel(text: group.0)
                            .padding(.horizontal, 12)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                        ForEach(group.1) { session in
                            SessionRow(session: session)
                        }
                    }

                    if app.sessions.isEmpty {
                        Text("No sessions yet. Start one with \u{2318}N.")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .padding(.horizontal, 12)
                            .padding(.top, 16)
                    }
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)

            footer
        }
        .frame(width: 256)
        .background(Theme.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.hairline).frame(width: 0.5)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            Text("APRIL · local runtime")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 12)

            HStack(spacing: 6) {
                Button {
                    app.pickWorkspace()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .font(.system(size: 13))
                        Text(app.workspaceLabel)
                            .font(Typeface.micro)
                            .lineLimit(1)
                    }
                    .foregroundStyle(Theme.bodyText)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(Capsule().fill(Theme.pill))
                    .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
                }
                .buttonStyle(TactileButtonStyle())
                .help("Choose the workspace folder used for attachments")

                Spacer(minLength: 0)

                ChromeIconButton(system: app.themeMode.icon, help: "Switch appearance", size: 28) {
                    app.setTheme(app.themeMode == .light ? .dark : .light)
                }
                ChromeIconButton(system: "gearshape", help: "Settings", size: 28) {
                    app.configOpen = true
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Theme.sidebar)
    }

    private func groupName(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if date > Date().addingTimeInterval(-7 * 86_400) { return "Previous 7 days" }
        return "Older"
    }
}

private struct SessionRow: View {
    @Environment(AppState.self) private var app
    let session: ChatSession
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2) {
            Button {
                Task { await app.restoreSession(session) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if session.pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.accent)
                        }
                        Text(session.title)
                            .font(Typeface.ui)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                    }
                    Text("\(session.messageCount) messages · \(Self.time(session.date))")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(app.activeSessionID == session.id ? Theme.hover : (hovering ? Theme.hover.opacity(0.6) : .clear))
                )
                .contentShape(Rectangle())
                .animation(Motion.fade, value: hovering)
                .animation(Motion.fade, value: app.activeSessionID)
            }
            .buttonStyle(.plain)
            .focusRing()
            .accessibilityAddTraits(app.activeSessionID == session.id ? .isSelected : [])

            if hovering || session.pinned || app.activeSessionID == session.id {
                Menu {
                    Button(session.pinned ? "Unpin" : "Pin") { app.togglePin(session) }
                    Button("Copy session ID") { app.copy(session.id) }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Session actions")
                .padding(.trailing, 4)
            }
        }
        .padding(.horizontal, 4)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(session.pinned ? "Unpin" : "Pin") { app.togglePin(session) }
            Button("Copy session ID") { app.copy(session.id) }
        }
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "h:mm a" : "MMM d"
        return formatter.string(from: date)
    }
}
