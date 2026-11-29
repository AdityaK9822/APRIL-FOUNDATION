import SwiftUI
import AppKit

/// Small telemetry sparkline, used by the device grid and the hover drawer.
struct Sparkline: View {
    var values: [Double]
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 1.4
    var filled: Bool = false

    var body: some View {
        GeometryReader { geo in
            let points = normalized(in: geo.size)
            ZStack {
                if filled, !points.isEmpty {
                    areaPath(points, height: geo.size.height)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.18), color.opacity(0.01)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Telemetry trend")
        .accessibilityValue(summary)
    }

    private var summary: String {
        guard let latest = values.last else { return "No samples" }
        let low = values.min() ?? latest
        let high = values.max() ?? latest
        return "\(values.count) samples, latest \(String(format: "%.1f", latest)), range \(String(format: "%.1f", low)) to \(String(format: "%.1f", high))"
    }

    private func areaPath(_ points: [CGPoint], height: CGFloat) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: CGPoint(x: first.x, y: height))
            path.addLine(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.addLine(to: CGPoint(x: last.x, y: height))
            path.closeSubpath()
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
