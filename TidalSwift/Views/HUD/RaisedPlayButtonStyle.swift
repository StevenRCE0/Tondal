import SwiftUI

struct RaisedPlayButtonStyle: ButtonStyle {
    let isRaised: Bool
    let isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        RaisedPlayButton(
            label: configuration.label,
            isRaised: isRaised,
            isPressed: isPressed,
            isClicked: configuration.isPressed
        )
    }
}

private struct RaisedPlayButton<Label: View>: View {
    let label: Label
    let isRaised: Bool
    let isPressed: Bool
    let isClicked: Bool

    @State private var isHovered = false

    private var showsCircle: Bool {
        isRaised && (!isHovered || isPressed)
    }

    var body: some View {
        label
            .opacity(isClicked ? 0.7 : 1)
            .padding(PlayerBar.raisedButtonOutset)
            .contentShape(.circle)
            .onHover { isHovered = $0 }
            .padding(-PlayerBar.raisedButtonOutset)
            .background {
                if isRaised {
                    RaisedCircle(isPressed: isPressed)
                        .padding(-PlayerBar.raisedButtonOutset)
                        .opacity(showsCircle ? 1 : 0)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .animation(isPressed ? .easeOut(duration: 0.07) : .spring(duration: 0.35, bounce: 0.45), value: isPressed)
            .animation(.easeInOut(duration: 0.2), value: isHovered)
            .animation(.easeInOut(duration: 0.25), value: isRaised)
    }
}

struct RaisedCircle: View {
    let isPressed: Bool

    private static let size = PlayerControlModifier.size + PlayerBar.raisedButtonOutset * 2

    var body: some View {
        PlayerCardBackground()
            .overlay {
                InnerShadowView(cornerRadius: Self.size / 2, isRaised: true, isPressed: isPressed)
            }
            .clipShape(.circle)
            .overlay {
                Circle()
                    .stroke(Artwork.border, lineWidth: 1)
            }
    }
}

#Preview {
    HStack {
        RaisedCircle(isPressed: false)
        RaisedCircle(isPressed: true)
    }
    .frame(width: 72, height: 32)
    .padding()
}
