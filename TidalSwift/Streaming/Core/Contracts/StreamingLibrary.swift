import Foundation

/// The user's favorites, ``StreamingCapabilities/favorites``
protocol StreamingLibrary: AnyObject {
	func favoriteArtists() async throws -> [MediaArtist]
	func favoriteAlbums() async throws -> [MediaAlbum]
	func favoriteTracks() async throws -> [MediaTrack]
	func favoriteVideos() async throws -> [MediaVideo]
	func favoritePlaylists() async throws -> [MediaPlaylist]
	func isFavorite(_ id: MediaID) async throws -> Bool
	func addFavorite(_ id: MediaID) async throws
	func removeFavorite(_ id: MediaID) async throws
}

extension StreamingLibrary {
	func favoriteArtists() async throws -> [MediaArtist] {
		throw StreamingServiceError.unsupported(.favorites)
	}
	
	func favoriteAlbums() async throws -> [MediaAlbum] {
		throw StreamingServiceError.unsupported(.favorites)
	}
	
	func favoriteTracks() async throws -> [MediaTrack] {
		throw StreamingServiceError.unsupported(.favorites)
	}
	
	func favoriteVideos() async throws -> [MediaVideo] {
		throw StreamingServiceError.unsupported(.favorites)
	}
	
	func favoritePlaylists() async throws -> [MediaPlaylist] {
		throw StreamingServiceError.unsupported(.favorites)
	}
	
	func isFavorite(_ id: MediaID) async throws -> Bool {
		throw StreamingServiceError.unsupported(.favorites)
	}
	
	func addFavorite(_ id: MediaID) async throws {
		throw StreamingServiceError.unsupported(.favorites)
	}
	
	func removeFavorite(_ id: MediaID) async throws {
		throw StreamingServiceError.unsupported(.favorites)
	}
}
