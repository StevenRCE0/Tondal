import Foundation
import SonosKit

nonisolated struct SonosRoomInfo: Identifiable, Hashable, Sendable {
	let id: String // primary UUID
	let name: String
	let ip: String
	let model: String
	let kind: RoomKind
	let software: String

	var kindLabel: String {
		switch kind {
		case .single: "Single"
		case .stereoPair: "Stereo Pair"
		case .homeTheater: "Home Theater"
		}
	}

	var iconName: String {
		switch kind {
		case .single: "hifispeaker"
		case .stereoPair: "hifispeaker.2"
		case .homeTheater: "tv.and.hifispeaker.fill"
		}
	}
}

nonisolated struct SonosGroupTarget: Identifiable, Hashable, Sendable {
	let id: String // coordinator UUID
	let coordinatorIP: String
	let rooms: [SonosRoomInfo]

	var coordinator: SonosRoomInfo? {
		rooms.first { $0.id == id } ?? rooms.first
	}

	/// Speakers of the S1 system, which stays at version 57, only play 16 bit
	var maxBitDepth: Int {
		let versions = rooms.compactMap { $0.software.split(separator: ".").first.flatMap { Int($0) } }
		return versions.contains { $0 <= 57 } ? 16 : 24
	}

	var displayName: String {
		switch rooms.count {
		case 0: return coordinatorIP
		case 1: return rooms[0].name
		default: return rooms.map(\.name).joined(separator: " + ")
		}
	}

	var compactName: String {
		guard let first = rooms.first else { return coordinatorIP }
		if rooms.count > 1 {
			return "\(first.name) +\(rooms.count - 1)"
		}
		return first.name
	}

	var iconName: String {
		if rooms.count > 1 {
			return "hifispeaker.2"
		}
		return rooms.first?.iconName ?? "hifispeaker"
	}

	var modelSummary: String {
		let models = rooms.map(\.model).filter { !$0.isEmpty }
		if models.isEmpty { return "Sonos" }
		return Array(NSOrderedSet(array: models)).compactMap { $0 as? String }.joined(separator: " · ")
	}
}

/// What a group plays, whoever started it
nonisolated struct SonosActivity: Hashable, Sendable {
	enum State {
		case playing, buffering, paused
	}

	let state: State
	let title: String

	init?(_ nowPlaying: SonosKit.NowPlaying) {
		let placeholder = SonosTrackMetadata.placeholder
		guard nowPlaying.title != placeholder.title || nowPlaying.artist != placeholder.artist else { return nil }
		switch nowPlaying.state {
		case "PLAYING": state = .playing
		case "TRANSITIONING": state = .buffering
		case "PAUSED_PLAYBACK": state = .paused
		default: return nil
		}
		title = [nowPlaying.title, nowPlaying.artist].filter { !$0.isEmpty }.joined(separator: " – ")
	}

	var label: String {
		let stateName = switch state {
		case .playing: "Playing"
		case .buffering: "Buffering…"
		case .paused: "Paused"
		}
		return title.isEmpty ? stateName : "\(stateName) · \(title)"
	}
}
