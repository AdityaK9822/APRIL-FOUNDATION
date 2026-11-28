import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                TopDockBarView()
                    .frame(height: 52)

                workspace
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .overlay(alignment: .leading) {
                        if app.sidebarVisible {
                            SidebarView()
                                .transition(.move(edge: .leading))
                                .zIndex(2)
                        }
                    }
                    .overlay(alignment: .trailing) {
                        if app.logsOpen {
                            LiveLogSidebar()
                                .transition(.move(edge: .trailing))
                                .zIndex(2)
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
