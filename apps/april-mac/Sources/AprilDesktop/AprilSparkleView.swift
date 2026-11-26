import SwiftUI
import AppKit

/// The living APRIL mark: eight nodes on a ring, a rotating inner triangle, and
/// a magenta→cyan gradient. Static at rest; rotates and breathes while a turn
/// or a learning probe is running.
struct AprilSparkleView: View {
    var active: Bool = false
    var size: CGFloat = 28

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var restAt: TimeInterval = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 40, paused: !active || reduceMotion)) { timeline in
            Canvas { context, canvas in
                let rect = CGRect(origin: .zero, size: canvas)
                let center = CGPoint(x: rect.midX, y: rect.midY)
                let time = timeline.date.timeIntervalSinceReferenceDate
                let phase = reduceMotion ? 0 : (active ? time : restAt)
                let breath = active && !reduceMotion ? 1 + 0.13 * sin(phase * 1.6) : 1
                let radius = min(rect.width, rect.height) * 0.34 * breath
                let spin = phase * 0.7

                let colors: [Color] = [Theme.accent, Theme.ink]
                let gradient = Gradient(colors: [Theme.accent, Theme.ink])

                var ring = Path()
                var points: [CGPoint] = []
                for index in 0..<8 {
                    let angle = spin + CGFloat(index) * (.pi / 4)
                    let point = CGPoint(
                        x: center.x + cos(angle) * radius,
                        y: center.y + sin(angle) * radius
                    )
                    points.append(point)
                    if index == 0 {
                        ring.move(to: point)
                    } else {
                        ring.addLine(to: point)
                    }
                }
                ring.closeSubpath()
                context.stroke(
                    ring,
                    with: .linearGradient(
                        gradient,
                        startPoint: CGPoint(x: rect.minX, y: rect.minY),
                        endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                    ),
                    lineWidth: max(0.9, size * 0.035)
                )

                var inner = Path()
                for index in 0..<3 {
                    let angle = -spin * 1.4 + CGFloat(index) * (2 * .pi / 3)
                    let point = CGPoint(
                        x: center.x + cos(angle) * radius * 0.42,
                        y: center.y + sin(angle) * radius * 0.42
                    )
                    if index == 0 { inner.move(to: point) } else { inner.addLine(to: point) }
                }
                inner.closeSubpath()
                context.stroke(inner, with: .color(Theme.accent.opacity(0.55)), lineWidth: 0.8)

                for (index, point) in points.enumerated() {
                    let dotRadius = max(1.6, size * 0.055)
                    let rect = CGRect(
                        x: point.x - dotRadius, y: point.y - dotRadius,
                        width: dotRadius * 2, height: dotRadius * 2
                    )
                    context.fill(Path(ellipseIn: rect), with: .color(colors[index % 2]))
                }

                let core = CGRect(
                    x: center.x - size * 0.035, y: center.y - size * 0.035,
                    width: size * 0.07, height: size * 0.07
                )
                context.fill(Path(ellipseIn: core), with: .color(Theme.ink.opacity(0.85)))
            }
        }
        .frame(width: size, height: size)
        .onChange(of: active) { _, isActive in
            if !isActive { restAt = Date().timeIntervalSinceReferenceDate }
        }
        .accessibilityHidden(true)
    }
}

/// A left-to-right sheen used on in-flight reasoning lines.
struct ShimmerModifier: ViewModifier {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = -1

    func body(content: Content) -> some View {
        if !active || reduceMotion {
            content
        } else {
            content
                .overlay(
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.35), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .scaleEffect(x: 0.4)
                    .offset(x: offset * 220)
                    .blendMode(.plusLighter)
                    .mask(content)
                    .allowsHitTesting(false)
                )
                .onAppear {
                    withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                        offset = 1
                    }
                }
        }
    }
}

extension View {
    func shimmering(_ active: Bool) -> some View {
        modifier(ShimmerModifier(active: active))
    }
}

/// Small telemetry sparkline, used by the device grid and the hover drawer.
struct Sparkline: View {
    var values: [Double]
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 1.4

    var body: some View {
        GeometryReader { geo in
            let points = normalized(in: geo.size)
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
            }
            .stroke(
                LinearGradient(
                    colors: [color.opacity(0.4), color],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func normalized(in size: CGSize) -> [CGPoint] {
        guard values.count > 1, let low = values.min(), let high = values.max() else { return [] }
        let span = max(high - low, 0.0001)
        return values.enumerated().map { index, value in
            CGPoint(
                x: CGFloat(index) / CGFloat(values.count - 1) * size.width,
                y: size.height - CGFloat((value - low) / span) * size.height
            )
        }
    }
}
