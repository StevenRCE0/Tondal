import SwiftUI

struct PlayerCardBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        #if canImport(AppKit)
            Color(nsColor: .controlBackgroundColor)
            .brightness(colorScheme == .light ? -0.025 : 0.04)
        #else
            Color(.secondarySystemBackground)
        #endif
    }
}

struct InnerShadowView: View {
    var cornerRadius: CGFloat = 4
    var isRaised = false
    var isPressed = false

    typealias PathOffsets = [Edge: CGFloat]

    private static let pressDelta: CGFloat = 4

    private var settings: [(blur: CGFloat, offsets: PathOffsets, colour: Color)] {
        let delta = isPressed ? Self.pressDelta : 0
        let offset: CGFloat = isRaised ? -4 : 4
        return [
            (
                blur: PlayerBar.panelBrimShadow.blur,
                offsets: [.top: delta, .bottom: -delta],
                colour: PlayerBar.panelBrimShadow.colour
            ),
            (
                blur: PlayerBar.panelDominantShadow.blur,
                offsets: [.top: offset + delta, .bottom: -offset - delta],
                colour: PlayerBar.panelDominantShadow.colour
            ),
        ]
    }

    private nonisolated struct Ring: Shape {
        let cornerRadius: CGFloat
        var offsets: PathOffsets

        var animatableData: AnimatablePair<CGFloat, CGFloat> {
            get { AnimatablePair(offsets[.top] ?? 0, offsets[.bottom] ?? 0) }
            set {
                offsets[.top] = newValue.first
                offsets[.bottom] = newValue.second
            }
        }

        func path(in bounds: CGRect) -> Path {
            var rect = bounds
            for (edge, amount) in offsets {
                switch edge {
                case .top:
                    rect.origin.y += amount
                    rect.size.height -= amount
                case .bottom: rect.size.height -= amount
                case .leading:
                    rect.origin.x += amount
                    rect.size.width -= amount
                case .trailing: rect.size.width -= amount
                }
            }

            var ring = Path(bounds.insetBy(dx: -24, dy: -24))
            ring.addPath(RoundedRectangle(cornerRadius: cornerRadius).path(in: rect))
            return ring
        }
    }

    var body: some View {
        ZStack {
            ForEach(Array(settings.enumerated()), id: \.offset) { _, item in
                Ring(cornerRadius: cornerRadius, offsets: item.offsets)
                    .fill(item.colour, style: FillStyle(eoFill: true))
                    .blur(radius: item.blur)
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .allowsHitTesting(false)
    }
}
