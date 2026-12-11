//
//  VolumeControl.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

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
                        playbackInfo.volume == 0 ? .isSelected : []
                    )
            }
            .buttonStyle(.plain)
            Slider(value: $playbackInfo.volume, in: 0...1) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.small)
            .tint(.secondary)
            .frame(minWidth: 80, idealWidth: 120)
            .frame(height: 30)
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private var speakerSymbol: some View {
        if playbackInfo.volume > 0.66 {
            Image(systemName: "speaker.3.fill")
        } else if playbackInfo.volume > 0.33 {
            Image(systemName: "speaker.2.fill")
        } else if playbackInfo.volume > 0 {
            Image(systemName: "speaker.1.fill")
        } else {
            Image(systemName: "speaker.fill")
        }
    }
}
