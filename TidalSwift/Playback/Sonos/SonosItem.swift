import Foundation

nonisolated struct SonosTrackMetadata: Equatable, Sendable {
	/// Of the silent track that a group with an empty queue gets
	static let placeholder = SonosTrackMetadata(title: "Tondal", artist: "Press play to start", album: "", artworkURL: nil)
	
	let title: String
	let artist: String
	let album: String
	let artworkURL: URL?
}

struct SonosItem: Equatable {
	let trackID: MediaID
	let fileURL: URL
	let pathExtension: String
	let metadata: SonosTrackMetadata
	let duration: Double
}

/// The tracks around the current one, `nil` where the queue ends or while they aren't downloaded
struct SonosNeighbors: Equatable {
	var previous: SonosItem?
	var next: SonosItem?
}

/// What `SonosTransportTracker` noticed on the speakers, without the app asking for it
nonisolated enum SonosTransportEvent: Equatable, Sendable {
	case resumed
	case paused
	/// - Parameter jumped: The position moved other than by playing, like a seek on the speakers
	case progressed(jumped: Bool)
	case finished
	/// Skipped on the speakers, which are at that track already
	case skippedToNext(isPlaying: Bool)
	case skippedToPrevious(isPlaying: Bool)
	/// Something else plays on the speakers now
	case takenOver
}

/// What happened to the item on the speakers, other than being controlled, which `SonosPlayer` sends as commands
nonisolated enum SonosPlayerEvent: Equatable, Sendable {
	case progressed
	case finished
	/// The speakers left the item, and the app didn't follow
	case leftItem
	/// Something else plays on the speakers now
	case takenOver
	case failed
}
