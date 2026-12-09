import Foundation

nonisolated struct MediaSearchResults: Hashable, Codable, Sendable {
	var artists: [MediaArtist] = []
	var albums: [MediaAlbum] = []
	var playlists: [MediaPlaylist] = []
	var tracks: [MediaTrack] = []
	var videos: [MediaVideo] = []
	/// The single best match, which is also in one of the lists
	var topHit: MediaID?
	
	static let empty = MediaSearchResults()
}
