import Foundation

nonisolated struct MediaVideo: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var title: String
	var duration: TimeInterval
	var artists: [MediaArtist] = []
	var artwork: MediaArtwork?
	var releaseDate: Date?
	var isExplicit = false
	/// Free-form, as video qualities differ between providers, e.g. "MP4_1080P"
	var quality: String?
	var dateAdded: Date?
	var webURL: URL?
}
