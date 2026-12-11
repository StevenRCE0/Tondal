//
//  PlayerControl.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct PlayerControlModifier: ViewModifier {
    static let size: CGFloat = 28

    let isActive: Bool
    let width: CGFloat?
    let bordered: Bool

    func body(content: Content) -> some View {
        content
            .frame(width: width, height: Self.size)
            .foregroundStyle(isActive ? .white : .secondary)
            .overlay {
                if bordered {
                    RoundedRectangle(cornerRadius: PlayerBar.controlCornerRadius, style: .circular)
                        .stroke(
                            isActive
                                ? AnyShapeStyle(Color.accentColor)
                                : AnyShapeStyle(
                                    PlayerBar.controlBorder
                                ),
                            lineWidth: 1
                        )
                        .padding(PlayerBar.controlInset)
                }
            }
            .background {
                if isActive {
                    RoundedRectangle(cornerRadius: PlayerBar.controlCornerRadius, style: .circular)
                        .fill(Color.accentColor)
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
