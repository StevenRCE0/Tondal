import SwiftUI

struct PlayerControlModifier: ViewModifier {
    static let size: CGFloat = 28

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    let isActive: Bool
    let width: CGFloat?
    let bordered: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: PlayerBar.controlCornerRadius,
            style: .circular
        )
        content
            .frame(width: width, height: Self.size)
            .foregroundStyle(
                PlayerBar.iconStyle(for: colorScheme, isActive: isActive)
            )
            .shadow(
                color: PlayerBar.iconShadowColor(
                    for: colorScheme,
                    isActive: isActive
                ),
                radius: PlayerBar.iconShadowRadius(
                    for: colorScheme,
                    isActive: isActive
                ),
                x: 0,
                y: PlayerBar.iconShadowOffsetY(
                    for: colorScheme,
                    isActive: isActive
                )
            )
            .opacity(isEnabled ? 1 : 0.4)
            .overlay {
                if bordered, !isActive {
                    shape
                        .stroke(
                            PlayerBar.controlBorderStyle(for: colorScheme),
                            lineWidth: 1
                        )
                        .padding(PlayerBar.controlInset)
                }
            }
            .background {
                if isActive {
                    shape
                        .fill(
                            Color.accentColor
                                .shadow(
                                    .inner(
                                        color: Color.black.opacity(0.16),
                                        radius: 1,
                                        x: 0,
                                        y: 0.75
                                    )
                                )
                        )
                        .overlay {
                            shape.fill(
                                PlayerBar.activeControlGradient(for: colorScheme)
                            )
                        }
                        .overlay {
                            shape.stroke(
                                PlayerBar.activeControlStroke(for: colorScheme),
                                lineWidth: 0.5
                            )
                        }
                        .shadow(
                            color: PlayerBar.activeControlHighlight(
                                for: colorScheme
                            ),
                            radius: 0,
                            x: 0,
                            y: 0.75
                        )
                        .padding(PlayerBar.controlInset)
                }
            }
            .contentShape(.rect)
    }
}

extension View {
    func playerControl(
        isActive: Bool = false,
        width: CGFloat? = PlayerControlModifier.size,
        bordered: Bool = false
    ) -> some View {
        modifier(
            PlayerControlModifier(
                isActive: isActive,
                width: width,
                bordered: bordered
            )
        )
    }
}
