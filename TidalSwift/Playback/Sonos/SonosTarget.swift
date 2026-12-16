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
