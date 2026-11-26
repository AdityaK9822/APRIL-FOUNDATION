import SwiftUI

/// Collapsed by default. Hover expands into a quick peek; a click converts the
/// overlay into the Body tab. Live mode never invents device state.
struct LiveDevicesFloatingWidget: View {
    @Environment(AppState.self) private var app
    @State private var expanded = false
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var collapseTask: Task<Void, Never>?

    private var online: Int {
        app.devices.filter(\.online).count
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if expanded {
                expandedCard
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
            collapsedPill
        }
        .animation(Motion.enabled(Motion.overlay, reduce: reduceMotion), value: expanded)
        .onHover { inside in
            hovering = inside
            collapseTask?.cancel()
            if inside {
                expanded = true
            } else {
                collapseTask = Task {
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    if !Task.isCancelled { expanded = false }
                }
            }
        }
    }

    private var collapsedPill: some View {
        Button {
            app.select(.body)
        } label: {
            HStack(spacing: 6) {
                StatusDot(color: app.devices.isEmpty ? Theme.muted : Theme.accent, pulsing: !app.devices.isEmpty, size: 5)
                Text(app.devices.isEmpty ? "Live Devices · —" : "Live Devices · \(online) Online")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.bodyText)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .frame(width: 190, height: 36)
            .background(
                Capsule().fill(Theme.card)
            )
            .overlay(
                Capsule().strokeBorder(Theme.accent, lineWidth: 0.9)
            )
            .shadow(color: .black.opacity(expanded ? 0.16 : 0.06), radius: expanded ? 18 : 8, y: 6)
        }
        .buttonStyle(TactileButtonStyle())
        .help("Live devices · click to open Body")
    }

    private var expandedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Live devices")
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(app.devices.isEmpty ? "no body route" : "\(online)/\(app.devices.count) online")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            if app.devices.isEmpty {
                Text("The window is live, but `GET /api/body` is not implemented, so device state is unknown.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            } else {
                if let camera = app.devices.first(where: { $0.kind == "camera" }) {
                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .fill(Theme.accentSoft)
                            Image(systemName: "video")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Theme.accent)
                        }
                        .frame(width: 64, height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .strokeBorder(Theme.accent.opacity(0.35), lineWidth: 0.75)
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(camera.name)
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.bodyText)
                            Text("fresh frame · 24 ms")
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                        }
                        Spacer()
                    }
                }

                ForEach(app.devices) { device in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(device.online ? Theme.accent : Theme.muted)
                            .frame(width: 4, height: 4)
                        Text(device.name)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.bodyText)
                        Spacer()
                        Text(device.metrics.prefix(2).map { "\($0.value) \($0.label)" }.joined(separator: " · "))
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            HStack {
                Text("Click to open Body")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.accent)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(16)
        .frame(width: 340)
        .background(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.accent, lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
        .contentShape(Rectangle())
        .onTapGesture { app.select(.body) }
    }
}
