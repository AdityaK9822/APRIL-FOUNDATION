import AppKit
import SwiftUI

struct TopDockBarView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabNamespace
    @State private var width: CGFloat = 1280
    @State private var hoveringTab: TopDockTab?
    @State private var hoveringRuntime = false
    @State private var alertShown = false

    var body: some View {
        HStack(spacing: 8) {
            WindowControls()

            HStack(spacing: 2) {
                ChromeIconButton(system: "sidebar.left", help: "Toggle sidebar  ⌘\\") {
                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) { app.sidebarVisible.toggle() }
                }
                ChromeIconButton(system: "chevron.left", help: "Back") {
                    app.goBack()
                }
                .disabled(!app.canGoBack)
                ChromeIconButton(system: "chevron.right", help: "Forward") {
                    app.goForward()
                }
                .disabled(!app.canGoForward)
            }

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                ForEach(TopDockTab.allCases) { tab in
                    tabButton(tab)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Button { app.configOpen = true } label: { runtimePill }
                    .buttonStyle(TactileButtonStyle())
                    .onHover { hoveringRuntime = $0 }
                    .animation(Motion.fade, value: hoveringRuntime)
                    .help("Runtime bridge")

                ChromeIconButton(
                    system: app.showLiveDevices ? "rectangle.on.rectangle" : "rectangle.dashed",
                    help: "Live devices  ⌘⇧L",
                    active: app.showLiveDevices
                ) {
                    withAnimation(Motion.enabled(Motion.overlay, reduce: reduceMotion)) { app.showLiveDevices.toggle() }
                }

                ChromeIconButton(
                    system: "info.circle",
                    help: "Live logs  ⌘I",
                    active: app.logsOpen
                ) {
                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) { app.logsOpen.toggle() }
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(height: 52)
        .glassPanel()
        .overlay(alignment: .bottom) {
            Separator()
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: DockWidthKey.self, value: proxy.size.width)
            }
        )
        .onPreferenceChange(DockWidthKey.self) { width = $0 }
        .onAppear {
            guard !reduceMotion else { alertShown = true; return }
            withAnimation(.easeOut(duration: 0.35)) { alertShown = true }
        }
    }

    private func tabButton(_ tab: TopDockTab) -> some View {
        let selected = app.tab == tab
        return Button {
            withAnimation(Motion.enabled(Motion.tab, reduce: reduceMotion)) { app.select(tab) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.icon)
                    .font(.system(size: 14, weight: .medium))
                if width >= 1120 {
                    Text(tab.title)
                        .font(Typeface.uiMedium)
                        .fixedSize()
                }
                if hasLiveDot(tab) {
                    Circle().fill(Theme.accent).frame(width: 4, height: 4)
                        .opacity(alertShown ? 1 : 0)
                        .offset(y: alertShown ? 0 : -6)
                }
            }
            .foregroundStyle(selected ? Theme.ink : Theme.bodyText)
            .padding(.horizontal, width >= 1120 ? 12 : 8)
            .frame(height: 32)
            .overlay {
                if hasLiveDot(tab) && !selected {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1)
                        .shadow(color: Theme.accent.opacity(0.2), radius: 4)
                        .opacity(alertShown ? 1 : 0)
                        .offset(y: alertShown ? 0 : -6)
                }
            }
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Theme.glassActive)
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .strokeBorder(Theme.glassBorder, lineWidth: 0.75)
                        )
                        .matchedGeometryEffect(id: "dockTab", in: tabNamespace)
                } else if hoveringTab == tab {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Theme.hover.opacity(0.6))
                }
            }
            .onHover { inside in
                if inside { hoveringTab = tab } else if hoveringTab == tab { hoveringTab = nil }
            }
            .animation(Motion.fade, value: hoveringTab)
        }
        .buttonStyle(TactileButtonStyle())
        .help("\(tab.title)  ⌘\(tab.shortcut)")
    }

    private var runtimePill: some View {
        HStack(spacing: 6) {
            StatusDot(
                color: app.runtime.isLive ? Theme.accent : Theme.muted,
                pulsing: app.runtime.isLive,
                size: 5
            )
            Text(app.runtime.isLive ? "127.0.0.1:\(String(app.client.port))" : app.runtime.label)
                .font(Typeface.micro)
                .foregroundStyle(Theme.bodyText)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Capsule().fill(hoveringRuntime ? Theme.hover : Theme.card))
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75))
    }

    private func hasLiveDot(_ tab: TopDockTab) -> Bool {
        switch tab {
        case .body: !app.devices.isEmpty
        case .tools: !app.mcpServers.isEmpty || !app.tools.isEmpty
        case .learning: !app.lessons.isEmpty
        default: false
        }
    }
}

/// Window controls drawn into the dock: 14pt, vertically centred in the 52pt
/// bar. Native titlebar buttons are hidden in `WindowProbeView`.
private struct WindowControls: View {
    @Environment(\.controlActiveState) private var activeState
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2) {
            dot(0xFF5F57, symbol: "xmark", label: "Close") {
                WindowRef.shared.window?.performClose(nil)
            }
            dot(0xFEBC2E, symbol: "minus", label: "Minimize") {
                WindowRef.shared.window?.miniaturize(nil)
            }
            dot(0x28C840, symbol: "arrow.up.left.and.arrow.down.right", label: "Zoom or full screen") {
                guard let window = WindowRef.shared.window else { return }
                if NSEvent.modifierFlags.contains(.option) {
                    window.zoom(nil)
                } else {
                    window.toggleFullScreen(nil)
                }
            }
        }
        .opacity(activeState == .inactive ? 0.5 : 1)
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .animation(Motion.fade, value: activeState)
    }

    private func dot(_ hex: UInt32, symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Color(hex: hex))
                if hovering {
                    Image(systemName: symbol)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.55))
                }
            }
            .overlay(Circle().strokeBorder(Color.black.opacity(0.10), lineWidth: 1))
            .frame(width: 14, height: 14)
            .frame(width: 20, height: 20)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct DockWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 1280
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
