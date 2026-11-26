import AppKit
import SwiftUI

@main
struct AprilDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some Scene {
        Window("APRIL", id: "main") {
            ContentView()
                .environment(app)
                .background(WindowConfigurator())
                .frame(minWidth: 980, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New session") {
                    Task { await app.newSession() }
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Quick Entry…") {
                    QuickEntryPanelController.shared.toggle()
                }
            }

            CommandMenu("Navigate") {
                Button("Quick search…") { app.paletteOpen = true }
                    .keyboardShortcut("k", modifiers: .command)
                Button("Toggle Sidebar") {
                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) { app.sidebarVisible.toggle() }
                }
                .keyboardShortcut("\\", modifiers: .command)
                Button("Toggle Live Devices") {
                    withAnimation(Motion.enabled(Motion.overlay, reduce: reduceMotion)) { app.showLiveDevices.toggle() }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Runtime Settings…") { app.configOpen = true }
                    .keyboardShortcut(",", modifiers: .command)

                Divider()

                ForEach(TopDockTab.allCases) { tab in
                    Button(tab.title) { app.select(tab) }
                        .keyboardShortcut(KeyEquivalent(Character(tab.shortcut)), modifiers: .command)
                }
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        AppState.shared.setTheme(AppState.shared.themeMode)
        QuickEntryPanelController.shared.install(app: AppState.shared)
        #if DEBUG
        ClientSelfCheck.run()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowProbeView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

@MainActor
enum ClientSelfCheck {
    static func run() {
        MarkdownView.selfCheck()
        assert(abs(MockData.aprilOcean.temperature - 0.69) < 0.0001, "temperature derivation")
        assert(!MockData.reply(for: "poll the nodes").activities.isEmpty, "body demo turn")
        assert(Typeface.textSizes.allSatisfy { $0 >= 12 }, "type scale floor")
        assert(zip(Typeface.textSizes, Typeface.textSizes.dropFirst()).allSatisfy { $0 >= $1 },
               "type scale must not invert")
        FileHandle.standardError.write(Data("april-desktop self-check ok\n".utf8))
    }
}

@MainActor
final class WindowRef {
    static let shared = WindowRef()
    weak var window: NSWindow?
}

final class WindowProbeView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.title = "APRIL"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 980, height: 640)
        window.backgroundColor = .windowBackgroundColor

        // The dock draws its own 14pt controls; the system ones would sit in
        // the 28pt titlebar strip instead of centring in the 52pt bar.
        WindowRef.shared.window = window
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = true
        }

        // SwiftUI restores the last frame; a display change can leave that frame
        // fully off-screen. Center only when no screen shows a usable slice.
        DispatchQueue.main.async {
            let usable = NSScreen.screens.map(\.visibleFrame).contains { screen in
                let intersection = screen.intersection(window.frame)
                return !intersection.isNull && intersection.width > 240 && intersection.height > 240
            }
            if !usable {
                window.center()
            }
        }
    }
}
