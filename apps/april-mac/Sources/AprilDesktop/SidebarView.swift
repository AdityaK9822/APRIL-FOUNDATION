import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var app
    @State private var hoveringNew = false

    private var groups: [(String, [ChatSession])] {
        let order = ["Today", "Yesterday", "Previous 7 days", "Older"]
        var buckets: [String: [ChatSession]] = [:]
        for session in app.savedSessions where !session.pinned && !session.archived {
            buckets[groupName(session.date), default: []].append(session)
        }
        return order.compactMap { name in
            guard let rows = buckets[name], !rows.isEmpty else { return nil }
            return (name, rows.sorted { $0.date > $1.date })
        }
    }

    private var pinnedSessions: [ChatSession] {
        app.savedSessions
            .filter { $0.pinned && !$0.archived }
            .sorted { $0.date > $1.date }
    }

    private var archivedSessions: [ChatSession] {
        app.savedSessions
            .filter(\.archived)
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        Sidebar(width: 256) {
            sidebarHeader
        } content: {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !pinnedSessions.isEmpty {
                        SidebarGroup(label: "Pinned") {
                            ForEach(pinnedSessions) { session in
                                SessionRow(session: session)
                            }
                        }
                    }

                    ForEach(groups, id: \.0) { group in
                        SidebarGroup(label: group.0) {
                            ForEach(group.1) { session in
                                SessionRow(session: session)
                            }
                        }
                    }

                    if app.savedSessions.isEmpty {
                        EmptyState(
                            icon: "bubble.left.and.bubble.right",
                            title: "No sessions yet",
                            detail: "Start one with \u{2318}N."
                        )
                    }

                    if !archivedSessions.isEmpty {
                        SidebarGroup(label: "Archived") {
                            ForEach(archivedSessions) { session in
                                SessionRow(session: session)
                            }
                        }
                    }
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
        } footer: {
            footer
        }
    }

    private var sidebarHeader: some View {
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
                .cardSurface(radius: Radius.sm, fill: hoveringNew ? Theme.hover : Theme.card)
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
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Separator()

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
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var draftTitle = ""

    private var isActive: Bool { app.activeSessionID == session.id }
    private var isArchived: Bool { session.archived }
    /// The dots only show on hover, when pinned, or while active — the slot is
    /// always laid out so the row never reflows when they fade in.
    private var showsActions: Bool { hovering || session.pinned || isActive }

    var body: some View {
        SidebarItem(isActive: isActive) {
            HStack(spacing: 2) {
                Button {
                    Task { await app.restoreSession(session) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            if app.unread.contains(session.id) {
                                Circle()
                                    .fill(Theme.accent)
                                    .frame(width: 6, height: 6)
                                    .accessibilityHidden(true)
                            }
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
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusRing()
                .accessibilityAddTraits(isActive ? .isSelected : [])

                Menu {
                    menuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(showsActions ? 1 : 0)
                .allowsHitTesting(showsActions)
                .accessibilityLabel("Session actions")
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.vertical, 8)
        }
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .animation(Motion.fade, value: isActive)
        .contextMenu { menuItems }
        .alert("Rename session", isPresented: $renaming) {
            TextField("Title", text: $draftTitle)
            Button("Save") { Task { await app.rename(session, to: draftTitle) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(session.title)”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await app.deleteSession(session) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes the transcript from the runtime database. Learned memory is kept.")
        }
    }

    @ViewBuilder private var menuItems: some View {
        Button("Mark as unread") { app.markUnread(session) }
        Button("Send to learning") { Task { await app.sendToLearning(session) } }
        Button(session.pinned ? "Unpin" : "Pin") { Task { await app.togglePin(session) } }
        Button("Rename…") {
            draftTitle = session.title
            renaming = true
        }
        Divider()
        Button(isArchived ? "Unarchive" : "Archive") {
            Task { await app.setArchived(session, !isArchived) }
        }
        Button("Delete…", role: .destructive) { confirmDelete = true }
        Divider()
        Button("Copy session ID") { app.copy(session.id) }
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "h:mm a" : "MMM d"
        return formatter.string(from: date)
    }
}
