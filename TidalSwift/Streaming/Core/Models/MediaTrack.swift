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
	/// False if the provider can't stream it at all, e.g. as it's not released yet or only in a format the app can't play
	var isPlayable = true
	var isrc: String?
	var bestQuality: AudioQualityTier?
	var hasSpatialAudio = false
	/// In dB, for loudness normalization
	var replayGain: Float?
	var peak: Float?
	/// When the track was added to the playlist or favorites it was loaded from
	var dateAdded: Date?
	var webURL: URL?
}
