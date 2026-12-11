//
//  TidalWidgetControl.swift
//  TidalWidget
//
//  Created by 砚渤 on 10/12/2026.
//

import AppIntents
import SwiftUI
import WidgetKit

@available(macOS 26.0, *)
struct TidalWidgetControl: ControlWidget {
	var body: some ControlWidgetConfiguration {
		StaticControlConfiguration(kind: WidgetShared.playPauseKind, provider: PlayingProvider()) { isPlaying in
			ControlWidgetToggle("Tondal", isOn: isPlaying, action: SetPlayingIntent()) { isPlaying in
				Label(isPlaying ? "Playing" : "Paused", systemImage: isPlaying ? "pause.fill" : "play.fill")
			}
		}
		.displayName("Play or Pause")
		.description("Plays or pauses Tondal.")
	}
}

@available(macOS 26.0, *)
struct RandomAlbumControl: ControlWidget {
	var body: some ControlWidgetConfiguration {
		StaticControlConfiguration(kind: WidgetShared.randomAlbumControlKind) {
			ControlWidgetButton(action: PlayRandomAlbumIntent()) {
				Label("Random Album", systemImage: "shuffle")
			}
		}
		.displayName("Play Random Album")
		.description("Plays a random album from your library in Tondal.")
	}
}

@available(macOS 26.0, *)
struct PlayingProvider: ControlValueProvider {
	var previewValue: Bool { false }
	
	func currentValue() async throws -> Bool {
		WidgetShared.isPlaying
	}
}

struct SetPlayingIntent: SetValueIntent {
	static let title: LocalizedStringResource = "Play or Pause Tondal"
	
	@Parameter(title: "Playing")
	var value: Bool
	
	func perform() async throws -> some IntentResult {
		WidgetShared.defaults?.set(value, forKey: WidgetShared.isPlayingKey)
		WidgetShared.send(value ? .play : .pause)
		return .result()
	}
}

struct PlayRandomAlbumIntent: AppIntent {
	static let title: LocalizedStringResource = "Play Random Album in Tondal"
	
	func perform() async throws -> some IntentResult {
		if let album = WidgetShared.albums.randomElement() {
			WidgetShared.play(albumId: album.id)
		}
		return .result()
	}
}
