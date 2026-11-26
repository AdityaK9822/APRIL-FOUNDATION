import SwiftUI

struct TopDockBarView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabNamespace
    @State private var width: CGFloat = 1280
    @State private var hoveringTab: TopDockTab?
    @State private var hoveringRuntime = false

    var body: some View {
        HStack(spacing: 8) {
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
            .padding(.leading, 78)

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
                    system: "chart.bar.xaxis",
                    help: "Turn inspector",
                    active: app.inspectorOpen
                ) {
                    withAnimation(Motion.enabled(Motion.overlay, reduce: reduceMotion)) { app.inspectorOpen.toggle() }
                }
            }
        }
        .padding(.trailing, 12)
        .frame(height: 52)
        .background(Theme.sidebar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: DockWidthKey.self, value: proxy.size.width)
            }
        )
        .onPreferenceChange(DockWidthKey.self) { width = $0 }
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
                }
            }
            .foregroundStyle(selected ? Theme.ink : Theme.bodyText)
            .padding(.horizontal, width >= 1120 ? 12 : 8)
            .frame(height: 32)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Theme.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .strokeBorder(Theme.hairline, lineWidth: 0.75)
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

private struct DockWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 1280
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
