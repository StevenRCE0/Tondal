import Foundation

/// The user's library, ``StreamingCapabilities/library``
protocol StreamingLibrary: AnyObject {
	func libraryArtists() async throws -> [MediaArtist]
	func libraryAlbums() async throws -> [MediaAlbum]
	func libraryTracks() async throws -> [MediaTrack]
	func libraryVideos() async throws -> [MediaVideo]
	func libraryPlaylists() async throws -> [MediaPlaylist]
	func isInLibrary(_ id: MediaID) async throws -> Bool
	func addToLibrary(_ id: MediaID) async throws
	func removeFromLibrary(_ id: MediaID) async throws
	/// Brings the library the service keeps up to date with its source, keeping the one it has if that fails
	func syncLibrary() async throws
}

extension StreamingLibrary {
	func libraryArtists() async throws -> [MediaArtist] {
		throw StreamingServiceError.unsupported(.library)
	}
	
	func libraryAlbums() async throws -> [MediaAlbum] {
		throw StreamingServiceError.unsupported(.library)
	}
	
	func libraryTracks() async throws -> [MediaTrack] {
		throw StreamingServiceError.unsupported(.library)
	}
	
	func libraryVideos() async throws -> [MediaVideo] {
		throw StreamingServiceError.unsupported(.library)
	}
	
	func libraryPlaylists() async throws -> [MediaPlaylist] {
		throw StreamingServiceError.unsupported(.library)
	}
	
	func isInLibrary(_ id: MediaID) async throws -> Bool {
		throw StreamingServiceError.unsupported(.library)
	}
	
	func addToLibrary(_ id: MediaID) async throws {
		throw StreamingServiceError.unsupported(.library)
	}
	
	func removeFromLibrary(_ id: MediaID) async throws {
		throw StreamingServiceError.unsupported(.library)
	}

	func syncLibrary() async throws {}
}
