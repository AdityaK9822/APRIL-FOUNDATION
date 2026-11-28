import SwiftUI

/// New chat: the hero is centred in the whole page.
struct NewChatLanding: View {
    @Environment(AppState.self) private var app

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.height < 700 {
                compact
            } else {
                hero.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
    }

    // MARK: Layout

    /// Short windows: keep the column scrollable instead of clipping the hero.
    private var compact: some View {
        ScrollView {
            VStack(spacing: 22) {
                hero
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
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

    private var starters: some View {
        HStack(spacing: 8) {
            ForEach(Self.starters, id: \.0) { starter in
                AprilButton(variant: .outline, size: .xs, title: starter.0) {
                    app.submit(starter.1)
                }
            }
        }
    }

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

