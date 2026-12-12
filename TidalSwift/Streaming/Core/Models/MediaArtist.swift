import Foundation

nonisolated struct MediaArtist: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var name: String
	var artwork: MediaArtwork?
	/// The part the artist played on a track or album, such as "MAIN" or "FEATURED", if the provider tells
	var role: String?
	/// How popular it is with the provider's listeners, or how often it was played in a local library. Only for sorting.
	var popularity: Int?
	var webURL: URL?
	/// When it was added to the library it was loaded from
	var dateAdded: Date?
}
