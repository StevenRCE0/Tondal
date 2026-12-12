import Foundation

nonisolated struct MediaTrack: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var title: String
	var version: String?
	var duration: TimeInterval
	var trackNumber: Int?
	var discNumber: Int?
	var artists: [MediaArtist] = []
	var album: MediaAlbum?
	var isExplicit = false
	var availability: MediaAvailability = .available
	var isrc: String?
	/// How popular it is with the provider's listeners, or how often it was played in a local library. Only for sorting.
	var popularity: Int?
	var bestQuality: AudioQualityTier?
	var hasSpatialAudio = false
	/// Has only a spatial audio version, no stereo one
	var isSpatialAudioOnly = false
	/// In dB, for loudness normalization
	var replayGain: Float?
	var peak: Float?
	/// When the track was added to the playlist or library it was loaded from
	var dateAdded: Date?
	var webURL: URL?
	
	var isPlayable: Bool {
		availability.isPlayable
	}
}
