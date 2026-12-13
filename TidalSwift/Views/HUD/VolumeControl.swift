import SwiftUI

struct VolumeControl: View {
    let player: Player

    @Environment(PlaybackInfo.self) private var playbackInfo

    var body: some View {
        @Bindable var playbackInfo = playbackInfo

        HStack(spacing: Inline.spacing) {
            Button(action: player.toggleMute) {
                speakerSymbol
                    .frame(width: 20, alignment: .leading)
                    .playerControl()
                    .accessibilityLabel("Mute")
                    .accessibilityAddTraits(
                        playbackInfo.isMuted ? .isSelected : []
                    )
            }
            .buttonStyle(.plain)
            Slider(value: $playbackInfo.volume, in: 0...1) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.small)
            .tint(playbackInfo.isMuted ? .quaternary : .secondary)
            .frame(minWidth: 80, idealWidth: 120)
            .frame(height: 30)
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private var speakerSymbol: some View {
        if playbackInfo.isMuted {
            Image(systemName: "speaker.slash.fill")
        } else {
            Image(
                systemName: "speaker.wave.3.fill",
                variableValue: Double(playbackInfo.volume)
            )
            .offset(y: -0.5)
        }
    }
}
