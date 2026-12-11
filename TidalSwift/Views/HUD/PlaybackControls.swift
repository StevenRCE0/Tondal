//
//  PlaybackControls.swift
//  TidalSwift
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "PlaybackControls")

struct PlaybackControls: View {
    let player: Player

    @Environment(PlaybackInfo.self) private var playbackInfo
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(ViewState.self) private var viewState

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
                if playbackInfo.playing {
                    Button {
                        player.pause()
                    } label: {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 16))
                            .playerControl()
                    }
                } else {
                    Button {
                        player.play()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16))
                            .playerControl()
                    }
                }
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
    }

    private var repeatStateAccessibilityValue: LocalizedStringResource {
        switch playbackInfo.repeatState {
        case .off: "Off"
        case .all: "All"
        case .single: "One"
        }
    }
}
