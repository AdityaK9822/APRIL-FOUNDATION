import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                TopDockBarView()
                    .frame(height: 52)

                HStack(spacing: 0) {
                    if app.sidebarVisible {
                        SidebarView()
                            .transition(.move(edge: .leading).combined(with: .opacity))
                            .zIndex(1)
                    }

                    workspace
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()

                    if app.logsOpen {
                        LiveLogSidebar()
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                            .zIndex(1)
                    }
                }
            }

            if app.tab != .body && app.showLiveDevices && !app.logsOpen {
                LiveDevicesFloatingWidget()
                    .padding(.top, 66)
                    .padding(.trailing, 18)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }

            if app.paletteOpen {
                PaletteOverlay()
            }
        }
        .animation(Motion.enabled(Motion.layout, reduce: reduceMotion), value: app.logsOpen)
        .background(Theme.canvas)
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $app.configOpen) {
            ConfigSheet()
                .environment(app)
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $app.mcpAddOpen) {
            MCPAddSheet()
                .environment(app)
                .presentationBackground(.clear)
        }
        .sheet(item: $app.selectedArtifact) { artifact in
            ArtifactSheet(artifact: artifact)
                .environment(app)
                .presentationBackground(.clear)
        }
        .task { await app.boot() }
    }

    @ViewBuilder
    private var workspace: some View {
        switch app.tab {
        case .home:
            HomeView()
        case .body:
            BodyTabView()
        case .learning:
            LearningTabView()
        case .workflows:
            WorkflowsTabView()
        case .tools:
            ToolsTabView()
        case .memory:
            MemoryTabView()
        case .code:
            CodeTabView()
        }
    }
}
