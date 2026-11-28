import SwiftUI

/// New chat: the hero is centred in the space above a lower recents band, so
/// hiding the band recentres it in the whole page.
struct NewChatLanding: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.height < 700 {
                compact
            } else {
                spread(proxy.size.height)
            }
        }
    }

    // MARK: Layout

    /// Hero centred in the space above the recents band; the band lives in the
    /// lower area. Hiding it gives the hero the whole page, so it recentres.
    private func spread(_ height: CGFloat) -> some View {
        let showsRecents = !app.recentSessionsHidden && !recentSessions.isEmpty
        let band = showsRecents ? min(max(height * 0.24, 190), 280) : 0
        return VStack(spacing: 0) {
            hero
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            if showsRecents {
                recents
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: band, alignment: .top)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if app.recentSessionsHidden && !recentSessions.isEmpty {
                showRecents
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }
        }
        .animation(
            Motion.enabled(Motion.layout, reduce: reduceMotion),
            value: app.recentSessionsHidden
        )
    }

    /// Short windows: keep the column scrollable instead of clipping the hero.
    private var compact: some View {
        ScrollView {
            VStack(spacing: 22) {
                hero
                if !app.recentSessionsHidden && !recentSessions.isEmpty {
                    recents
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) {
            if app.recentSessionsHidden && !recentSessions.isEmpty {
                showRecents.padding(.bottom, 10)
            }
        }
    }

    private var hero: some View {
        VStack(spacing: 22) {
            greeting
            ComposerView()
            starters
        }
        .frame(maxWidth: 740)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
    }

    private var greeting: some View {
        VStack(spacing: 10) {
            LogoMark(size: 80)
            Text("APRIL · Embodied Local Runtime")
                .font(Typeface.display)
                .tracking(-0.56)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Text("A terminal that can reach the body: telemetry, lessons, tools, and the workspace.")
                .font(Typeface.ui)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            if !app.runtime.isLive {
                HStack(spacing: 6) {
                    Circle().fill(Theme.muted).frame(width: 5, height: 5)
                    Text("Demo data · no runtime on \(app.endpoint)")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(Theme.pill))
            }
        }
    }

    private var recentSessions: [ChatSession] {
        Array(app.savedSessions.filter { $0.id != app.activeSessionID }.prefix(3))
    }

    private var starters: some View {
        HStack(spacing: 8) {
            ForEach(Self.starters, id: \.0) { starter in
                AprilButton(variant: .outline, size: .xs, title: starter.0) {
                    app.submit(starter.1)
                }
            }
        }
    }

    private var recents: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                MicroLabel(text: "Recent sessions")
                Spacer()
                Button {
                    app.paletteOpen = true
                } label: {
                    HStack(spacing: 5) {
                        Text("All sessions")
                            .font(Typeface.micro)
                        Kbd(keys: "⌘K")
                    }
                    .foregroundStyle(Theme.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusRing()
                Button {
                    app.recentSessionsHidden = true
                } label: {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusRing()
                .help("Hide recent sessions")
                .accessibilityLabel("Hide recent sessions")
            }

            LazyVGrid(columns: Self.sessionColumns, spacing: 12) {
                ForEach(recentSessions) { session in
                    RecentSessionCard(session: session)
                }
            }
        }
        .padding(.top, 4)
    }

    private var showRecents: some View {
        Button {
            app.recentSessionsHidden = false
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .medium))
                Text("Recent sessions")
                    .font(Typeface.micro)
            }
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(Theme.pill))
            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusRing()
        .help("Show recent sessions")
        .accessibilityLabel("Show recent sessions")
    }

    private static let sessionColumns = Array(
        repeating: GridItem(.flexible(), spacing: 12),
        count: 3
    )

    private static let starters: [(String, String)] = [        ("Poll ESP32 nodes", "Poll the three ESP32 nodes and tell me whether anything is out of band."),
        ("Run a probe", "Run one Harness² proposal on the memory target and report the selected candidate."),
        ("Inspect MCP", "List the MCP servers, their transports, and which ones are enabled."),
        ("Edit firmware", "Review the node-arm firmware diff and flag anything risky."),
        ("Persona check", "Would the verifier profile inherit lessons learned under APRIL?")
    ]
}

/// The app mark: the flame black hole rendered from `Resources/logo.html`
/// (`logo-mark.png`, feathered alpha) and copied into the bundle by
/// `build-app.sh`.
struct LogoMark: View {
    var size: CGFloat = 54

    private static let image: NSImage? = {
        guard let url = Bundle.main.url(forResource: "logo-mark", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

private struct RecentSessionCard: View {
    @Environment(AppState.self) private var app
    let session: ChatSession
    @State private var hovering = false

    var body: some View {
        Button {
            Task { await app.restoreSession(session) }
        } label: {
            Card(padding: 14, spacing: 0, isHovering: hovering) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 6) {
                        Text(session.title)
                            .font(Typeface.h3)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2, reservesSpace: true)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if session.pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.accent)
                                .padding(.top, 3)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Text("\(session.messageCount) messages · \(Self.time(session.date))")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(hovering ? Theme.accent : Theme.muted.opacity(0.55))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(TactileButtonStyle())
        .focusRing()
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .accessibilityLabel(
            "\(session.title), \(session.messageCount) messages, \(Self.time(session.date))"
        )
        .accessibilityHint("Restore this session")
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "h:mm a" : "MMM d"
        return formatter.string(from: date)
    }
}
