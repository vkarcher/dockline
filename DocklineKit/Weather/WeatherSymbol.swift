import SwiftUI

/// The sky as a symbol: grey clouds with a coloured sun, rain or lightning, which reads on light and dark glass alike.
public struct WeatherSymbol: View {
    let code: Int
    let isDay: Bool
    let size: CGFloat

    public init(code: Int, isDay: Bool, size: CGFloat) { (self.code, self.isDay, self.size) = (code, isDay, size) }

    public var body: some View {
        let (first, second, third) = styles
        Image(systemName: WeatherCode.symbol(code, isDay: isDay)).symbolRenderingMode(.palette)
            .foregroundStyle(first, second, third)
            .font(.system(size: size))
            .accessibilityLabel(Text(WeatherCode.title(code)))
    }

    /// In the order of the symbol's own layers.
    private var styles: (AnyShapeStyle, AnyShapeStyle, AnyShapeStyle) {
        let cloud = AnyShapeStyle(.secondary), moon = AnyShapeStyle(.primary.opacity(0.85))
        return switch code {
        case 0: isDay ? (AnyShapeStyle(.yellow), AnyShapeStyle(.yellow), cloud) : (moon, cloud, cloud)
        case 1, 2: (cloud, isDay ? AnyShapeStyle(.orange) : moon, cloud)
        case 51...67, 80...82: (cloud, AnyShapeStyle(.cyan), cloud)
        case 71...77, 85, 86: (cloud, moon, cloud)
        case 95...99: (cloud, AnyShapeStyle(.yellow), AnyShapeStyle(.cyan))
        default: (cloud, cloud, cloud)
        }
    }
}

/// One scale of colours for every temperature, from frost to heat.
public enum Temperature {
    private static let stops: [(degrees: Double, color: Color)] = [(-5, .indigo), (3, .blue), (10, .cyan), (17, .green), (23, .yellow), (29, .orange), (35, .red)]

    static func color(_ degrees: Double) -> Color {
        guard let next = stops.firstIndex(where: { $0.degrees >= degrees }) else { return .red }
        guard next > 0 else { return stops[0].color }
        let from = stops[next - 1], to = stops[next]
        return from.color.mix(with: to.color, by: (degrees - from.degrees) / (to.degrees - from.degrees))
    }

    public static func colors(from low: Double, to high: Double) -> [Color] { (0...4).map { color(low + (high - low) * Double($0) / 4) } }
}
