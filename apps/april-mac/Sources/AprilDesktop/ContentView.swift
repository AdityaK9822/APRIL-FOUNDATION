import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                TopDockBarView()
                    .frame(height: 52)

                HStack(spacing: 0) {
                    if app.sidebarVisible {
                        SidebarView()
                            .transition(.move(edge: .leading))
                    }

                    workspace
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .overlay(alignment: .trailing) {
                            if app.logsOpen {
                                LiveLogSidebar()
                                    .transition(.move(edge: .trailing))
                                    .zIndex(2)
                            }
                        }
                }
            }

            if app.paletteOpen {
                PaletteOverlay()
            }
        }
        .background {
            ZStack {
                Theme.canvas
                // One ambient light source gives the glass something to
                // refract; without it the dark canvas makes any blur black.
                RadialGradient(
                    colors: [Color.white.opacity(0.055), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 900
                )
                RadialGradient(
                    colors: [Color.white.opacity(0.035), .clear],
                    center: .bottomTrailing,
                    startRadius: 0,
                    endRadius: 800
                )
            }
            .ignoresSafeArea()
        }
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
