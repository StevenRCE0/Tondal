//
//  TidalWidgetControl.swift
//  TidalWidget
//
//  Created by 砚渤 on 10/12/2026.
//

import AppIntents
import SwiftUI
import WidgetKit

/// Plays or pauses Tondal from Control Center or the menu bar, showing whether it plays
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

/// Plays a random album from the library in Tondal, like the Random Album widget's Play button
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

/// What the app last told about its player, as the controls can't ask it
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
		// Shown right away. The app sets it again once the player has changed.
		WidgetShared.defaults?.set(value, forKey: WidgetShared.isPlayingKey)
		WidgetShared.send(value ? .play : .pause)
		return .result()
	}
}

/// A fresh pick on every press, as a control has no interval of its own
struct PlayRandomAlbumIntent: AppIntent {
	static let title: LocalizedStringResource = "Play Random Album in Tondal"
	
	func perform() async throws -> some IntentResult {
		if let album = WidgetShared.albums.randomElement() {
			WidgetShared.play(albumId: album.id)
		}
		return .result()
	}
}
