import OSLog
import SwiftUI

private let logger = Logger(category: "PlaybackControls")

struct PlaybackControls: View {
    let player: Player

    @Environment(PlaybackInfo.self) private var playbackInfo
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(SonosManager.self) private var sonosManager

    @State private var isSpeakerButtonPressed = false

    var body: some View {
        HStack(spacing: PlayerBar.buttonSpacing) {
            Button {
                playbackInfo.shuffle.toggle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 12))
                    .playerControl(isActive: playbackInfo.shuffle)
                    .accessibilityLabel("Shuffle")
                    .accessibilityAddTraits(
                        playbackInfo.shuffle ? .isSelected : []
                    )
                    .help("Shuffle")
            }
            .buttonStyle(.plain)

            HStack(spacing: PlayerBar.controlSpacing) {
                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 14))
                        .playerControl()
                }
                Button {
                    player.togglePlay()
                } label: {
                    Image(systemName: playbackInfo.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 16))
                        .playerControl()
                }
                .buttonStyle(
                    RaisedPlayButtonStyle(
                        isRaised: sonosManager.showsButtonIndicator,
                        isPressed: isSpeakerButtonPressed
                    )
                )
                .help(sonosHelp)
                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14))
                        .playerControl()
                }
            }
            .buttonStyle(.plain)
            .disabled(queueInfo.queue.isEmpty)

            Button {
                player.playbackInfo.repeatState = player.playbackInfo
                    .repeatState.next()
                logger.debug(
                    "Repeat: \(String(describing: player.playbackInfo.repeatState))"
                )
            } label: {
                Image(
                    systemName: playbackInfo.repeatState == .single
                        ? "repeat.1" : "repeat"
                )
                .font(.system(size: 12))
                .playerControl(isActive: playbackInfo.repeatState != .off)
                .accessibilityLabel("Repeat")
                .accessibilityValue(repeatStateAccessibilityValue)
                .help("Repeat")
            }
            .buttonStyle(.plain)
        }
        .task(id: sonosManager.pressCount) {
            guard sonosManager.isShowingPress else { return }
            isSpeakerButtonPressed = true
            try? await Task.sleep(for: .milliseconds(180))
            isSpeakerButtonPressed = false
        }
    }

    private var sonosHelp: String {
        if sonosManager.isButtonConnected {
            "Connected to the Sonos Button"
        } else if sonosManager.showsButtonIndicator {
            "Ready to Hand Off to Sonos"
        } else {
            ""
        }
    }

    private var repeatStateAccessibilityValue: LocalizedStringResource {
        switch playbackInfo.repeatState {
        case .off: "Off"
        case .all: "All"
        case .single: "One"
        }
    }
}
