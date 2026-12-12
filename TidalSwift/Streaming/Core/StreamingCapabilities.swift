import Foundation

/// The optional features a provider offers. The UI hides what the active provider lacks,
/// and the matching ``StreamingService`` requirements may keep their default, which throws ``StreamingServiceError/unsupported(_:)``.
nonisolated struct StreamingCapabilities: OptionSet, Hashable, Sendable {
	let rawValue: Int
	
	init(rawValue: Int) {
		self.rawValue = rawValue
	}
	
	static let library = StreamingCapabilities(rawValue: 1 << 0)
	static let playlistEditing = StreamingCapabilities(rawValue: 1 << 1)
	static let videos = StreamingCapabilities(rawValue: 1 << 2)
	static let mixes = StreamingCapabilities(rawValue: 1 << 3)
	static let newReleases = StreamingCapabilities(rawValue: 1 << 4)
	static let radio = StreamingCapabilities(rawValue: 1 << 5)
	static let lyrics = StreamingCapabilities(rawValue: 1 << 6)
	static let credits = StreamingCapabilities(rawValue: 1 << 7)
	static let artistBios = StreamingCapabilities(rawValue: 1 << 8)
	static let spatialAudio = StreamingCapabilities(rawValue: 1 << 9)
	/// Streams may be stored as files for offline playback, as the provider's terms allow
	static let downloads = StreamingCapabilities(rawValue: 1 << 10)
	/// Items can be added to and removed from the library, which a read-only library like the Music app's can't
	static let libraryEditing = StreamingCapabilities(rawValue: 1 << 11)
}

nonisolated extension StreamingCapabilities: CustomStringConvertible {
	private static let names: [(StreamingCapabilities, String)] = [
		(.library, "library"),
		(.playlistEditing, "playlist editing"),
		(.videos, "videos"),
		(.mixes, "mixes"),
		(.newReleases, "new releases"),
		(.radio, "radio"),
		(.lyrics, "lyrics"),
		(.credits, "credits"),
		(.artistBios, "artist bios"),
		(.spatialAudio, "spatial audio"),
		(.downloads, "downloads"),
		(.libraryEditing, "library editing"),
	]
	
	var description: String {
		Self.names.filter { contains($0.0) }.map(\.1).joined(separator: ", ")
	}
}
