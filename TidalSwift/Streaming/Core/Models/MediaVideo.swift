import Foundation

nonisolated struct MediaVideo: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var title: String
	var duration: TimeInterval
	var artists: [MediaArtist] = []
	var artwork: MediaArtwork?
	var releaseDate: Date?
	var isExplicit = false
	var availability: MediaAvailability = .available
	/// Free-form, as video qualities differ between providers, e.g. "MP4_1080P"
	var quality: String?
	/// How popular it is with the provider's listeners, or how often it was played in a local library. Only for sorting.
	var popularity: Int?
	var dateAdded: Date?
	var webURL: URL?
}
