import Foundation

nonisolated struct MediaLyrics: Hashable, Codable, Sendable {
	var text: String
	/// Sorted by time. Nil if the provider has no timed lyrics for the track.
	var syncedLines: [MediaLyricsLine]?
	var isRightToLeft = false
	var source: String?
}

nonisolated struct MediaLyricsLine: Hashable, Codable, Sendable {
	/// Seconds from the start of the track
	let time: TimeInterval
	let text: String
}
