import SwiftUI

/// A smooth line whose colour follows its height, over a glow that fades downward. Drawn in one Canvas, redrawn only when
/// its values change.
struct GradientGraph: View, Equatable {
    struct Point: Equatable {
        /// From 0 to 1, left to right.
        let x: Double
        /// From 0 to 1, bottom to top; nil leaves a hole.
        let y: Double?
    }

    let points: [Point]
    /// From the lowest value to the highest.
    let colors: [Color]
    var lineWidth: CGFloat = 1.5
    var marksLast = false
    var glows = true

    var body: some View {
        Canvas { context, size in
            let runs = Self.runs(points).map { $0.map { CGPoint(x: $0.x * size.width, y: Self.inset + (1 - $0.y) * (size.height - 2 * Self.inset)) } }
            // Vertical: the same height always has the same colour, whatever the moment.
            let gradient = Gradient(colors: colors.reversed())
            let top = CGPoint.zero, bottom = CGPoint(x: 0, y: size.height)
            for run in runs {
                let line = Self.curve(run)
                guard let first = run.first, let last = run.last else { continue }
                var area = line
                area.addLine(to: CGPoint(x: last.x, y: size.height))
                area.addLine(to: CGPoint(x: first.x, y: size.height))
                area.closeSubpath()
                let peak = run.map(\.y).min() ?? 0
                let glow = colors.last ?? .accentColor
                if glows {
                    context.fill(area, with: .linearGradient(Gradient(colors: [glow.opacity(0.38), glow.opacity(0)]),
                                                             startPoint: CGPoint(x: 0, y: peak), endPoint: bottom))
                }
                context.stroke(line, with: .linearGradient(gradient, startPoint: top, endPoint: bottom),
                               style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
            if marksLast, let last = runs.last?.last {
                let side = lineWidth * 2.6
                context.fill(Path(ellipseIn: CGRect(x: last.x - side / 2, y: last.y - side / 2, width: side, height: side)),
                             with: .linearGradient(gradient, startPoint: top, endPoint: bottom))
            }
        }
        .accessibilityHidden(true)
    }

    /// Room for the line's own thickness and its last dot.
    private static let inset = 2.0

    /// The stretches between holes.
    nonisolated static func runs(_ points: [Point]) -> [[(x: Double, y: Double)]] {
        points.reduce(into: [[]]) { runs, point in
            if let y = point.y { runs[runs.count - 1].append((point.x, min(max(y, 0), 1))) } else { runs.append([]) }
        }
        .filter { !$0.isEmpty }
    }

    /// Horizontal control points halfway: smooth, and never above or below the values it joins.
    private static func curve(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for (from, to) in zip(points, points.dropFirst()) {
            let middle = (from.x + to.x) / 2
            path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
        }
        return path
    }
}
