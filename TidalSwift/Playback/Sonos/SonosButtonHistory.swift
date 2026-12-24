import Foundation

/// When the buttons of a speaker were touched. Sonos has no API for that, but its diagnostics list what its light did,
/// which flashes for a touch and not for a command from an app. Undocumented, so it can be missing.
nonisolated struct SonosButtonHistory: Equatable, Sendable {
	let lastTouch: Date?
	
	/// Returns `nil` if none of the rooms has a history
	static func load(for rooms: [SonosRoomInfo]) async -> SonosButtonHistory? {
		await withTaskGroup(of: SonosButtonHistory?.self) { tasks in
			for room in rooms {
				tasks.addTask {
					await SonosLightEntry.load(from: room).map { SonosButtonHistory($0, touch: .touch(on: room)) }
				}
			}
			var histories: [SonosButtonHistory] = []
			for await history in tasks {
				if let history {
					histories.append(history)
				}
			}
			return histories.isEmpty ? nil : SonosButtonHistory(lastTouch: histories.compactMap(\.lastTouch).max())
		}
	}
	
	private init(lastTouch: Date?) {
		self.lastTouch = lastTouch
	}
	
	init(_ entries: [SonosLightEntry], touch: SonosLightPattern) {
		lastTouch = entries.last { $0.pattern == touch }?.date
	}
	
	/// Whether a button made the speakers play or pause. The volume's flash as well, so only a touch right before that does.
	/// - Parameters:
	///   - previous: From when they last started or stopped, so that the touch that led to it isn't taken for a new one
	///   - date: When they were last seen before the change
	func hasTouch(after previous: SonosButtonHistory, since date: Date) -> Bool {
		guard let lastTouch else { return false }
		return lastTouch > previous.lastTouch ?? .distantPast && lastTouch > date.addingTimeInterval(-1.5)
	}
}
