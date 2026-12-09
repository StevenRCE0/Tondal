import Foundation

nonisolated struct MediaPlaylist: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var title: String
	var description: String?
	var creatorName: String?
	var artwork: MediaArtwork?
	var trackCount: Int
	var videoCount = 0
	var duration: TimeInterval?
	var created: Date?
	var lastUpdated: Date?
	var isPublic = false
	/// Whether the logged-in user may edit it with ``StreamingPlaylistEditing``
	var isOwnedByUser = false
	var webURL: URL?
}
