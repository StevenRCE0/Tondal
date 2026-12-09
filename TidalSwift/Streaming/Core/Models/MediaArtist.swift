import Foundation

nonisolated struct MediaArtist: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var name: String
	var artwork: MediaArtwork?
	/// The part the artist played on a track or album, such as "MAIN" or "FEATURED", if the provider tells
	var role: String?
	var webURL: URL?
}
