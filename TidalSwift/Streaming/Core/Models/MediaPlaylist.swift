import Foundation

nonisolated enum MediaPlaylistKind: String, Codable, Sendable {
	/// Made by a user, the logged-in one or another
	case user
	/// Made by the provider
	case editorial
	/// Made by an artist
	case artist
}

nonisolated struct MediaPlaylist: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var title: String
	var description: String?
	var creatorName: String?
	var kind: MediaPlaylistKind = .user
	var artwork: MediaArtwork?
	var trackCount: Int
	var videoCount = 0
	var duration: TimeInterval?
	var created: Date?
	var lastUpdated: Date?
	var isPublic = false
	/// How popular it is with the provider's listeners, or how often it was played in a local library. Only for sorting.
	var popularity: Int?
	/// Whether the logged-in user may edit it with ``StreamingPlaylistEditing``
	var isOwnedByUser = false
	var webURL: URL?
	/// When it was added to the library it was loaded from
	var dateAdded: Date?
}
