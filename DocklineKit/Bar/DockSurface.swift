import SwiftUI

/// The glass under a widget or a drawer, the Dock's own material.
struct DockSurface: ViewModifier {
    let radius: CGFloat
    #if DEBUG
    @Environment(\.drawsFlatSurfaces) private var isFlat
    #endif

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if DEBUG
        if isFlat {
            content.background(.background.opacity(0.55), in: shape).overlay(shape.strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
        } else {
            glass(content, shape)
        }
        #else
        glass(content, shape)
        #endif
    }

    /// The system draws no edge around glass in a window that never becomes active; the Dock has one.
    private func glass(_ content: Content, _ shape: RoundedRectangle) -> some View {
        content
            .background(.white.opacity(0.035), in: shape)
            .glassEffect(.regular, in: shape)
            .overlay {
                shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.24), location: 0), .init(color: .white.opacity(0.07), location: 0.3),
                                                          .init(color: .white.opacity(0.07), location: 0.7), .init(color: .white.opacity(0.17), location: 1)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// The system's lesser greys nearly vanish on dark glass; these stay readable.
    func dockForeground() -> some View {
        foregroundStyle(Color.primary, Color.primary.opacity(0.62), Color.primary.opacity(0.4))
    }
}

#if DEBUG
extension EnvironmentValues {
    /// Liquid Glass draws nothing in a window that is never put on screen: the offscreen renders use a plain plate.
    @Entry var drawsFlatSurfaces = false
}
#endif
