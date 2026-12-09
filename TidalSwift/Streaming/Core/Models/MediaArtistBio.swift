import Foundation

nonisolated struct MediaArtistBio: Hashable, Codable, Sendable {
	var text: String
	var source: String?
	var lastUpdated: Date?
}
