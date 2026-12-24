import Foundation

/// What a speaker's light did, as its diagnostics describe it
nonisolated struct SonosLightPattern: Codable, Hashable, Sendable {
	struct Step: Codable, Hashable, Sendable {
		let color: String
		/// In milliseconds
		let hold: Int
	}
	
	let steps: [Step]
	
	/// The flash for a touched button, as seen on a Sonos Play
	static let defaultTouch = SonosLightPattern(steps: [Step(color: "FFFFFF", hold: 250)])
	private static let learnedTouchesKey = "SonosManager.learnedTouches"
	
	/// The flashes learned from the user, by room ID
	static var learnedTouches: [String: SonosLightPattern] {
		get {
			UserDefaults.standard.data(forKey: learnedTouchesKey)
				.flatMap { try? JSONDecoder().decode([String: SonosLightPattern].self, from: $0) } ?? [:]
		}
		set {
			UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: learnedTouchesKey)
		}
	}
	
	static func touch(on room: SonosRoomInfo) -> SonosLightPattern {
		learnedTouches[room.id] ?? defaultTouch
	}
}

nonisolated struct SonosLightEntry: Equatable, Sendable {
	private static let session: URLSession = {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.timeoutIntervalForRequest = 3
		return URLSession(configuration: configuration)
	}()
	
	let date: Date
	let pattern: SonosLightPattern
	
	/// The last things the room's light did, oldest first. Returns `nil` if the speaker doesn't tell.
	static func load(from room: SonosRoomInfo) async -> [SonosLightEntry]? {
		guard let url = URL(string: "http://\(room.ip):1400/status/leds"),
			  let (data, _) = try? await session.data(from: url) else { return nil }
		return parse(String(decoding: data, as: UTF8.self))
	}
	
	static func parse(_ diagnostics: String) -> [SonosLightEntry]? {
		guard diagnostics.contains("<LedPatternInfo") else { return nil }
		let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
		return diagnostics
			.matches(of: /<LedPatternEntry time="([^"]+)"[^>]*>(.*?)<\/LedPatternEntry>/.dotMatchesNewlines())
			.compactMap { entry in
				guard let date = try? format.parse(String(entry.1)) else { return nil }
				let steps = entry.2.matches(of: /<LedStepEntry rgb="([0-9A-Fa-f]+)" hold="([0-9]+)"/).compactMap { step in
					Int(step.2).map { SonosLightPattern.Step(color: step.1.uppercased(), hold: $0) }
				}
				return SonosLightEntry(date: date, pattern: SonosLightPattern(steps: steps))
			}
	}
}
