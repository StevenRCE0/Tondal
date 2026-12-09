import Foundation
import TidalSwiftLib

extension TidalStreamingService {
	func favoriteArtists() async throws -> [MediaArtist] {
		try await favorites().artists().orThrow().map(\.item.media)
	}
	
	func favoriteAlbums() async throws -> [MediaAlbum] {
		try await favorites().albums().orThrow().map(\.item.media)
	}
	
	func favoriteTracks() async throws -> [MediaTrack] {
		try await favorites().tracks().orThrow().map { favorite in
			var track = favorite.item.media
			track.dateAdded = favorite.created
			return track
		}
	}
	
	func favoriteVideos() async throws -> [MediaVideo] {
		try await favorites().videos().orThrow().map { favorite in
			var video = favorite.item.media
			video.dateAdded = favorite.created
			return video
		}
	}
	
	func favoritePlaylists() async throws -> [MediaPlaylist] {
		let userId = session.userId
		return try await favorites().playlists().orThrow().map { $0.playlist.media(userId: userId) }
	}
	
	func isFavorite(_ id: MediaID) async throws -> Bool {
		let favorites = try favorites()
		let contains: Bool? = switch id.kind {
		case .artist: try await favorites.doFavoritesContainArtist(artistId: intValue(of: id, kind: .artist))
		case .album: try await favorites.doFavoritesContainAlbum(albumId: intValue(of: id, kind: .album))
		case .track: try await favorites.doFavoritesContainTrack(trackId: intValue(of: id, kind: .track))
		case .video: try await favorites.doFavoritesContainVideo(videoId: intValue(of: id, kind: .video))
		case .playlist: try await favorites.doFavoritesContainPlaylist(playlistId: ownValue(of: id, kind: .playlist))
		case .mix: throw StreamingServiceError.foreignID(id)
		}
		return try contains.orThrow()
	}
	
	func addFavorite(_ id: MediaID) async throws {
		let favorites = try favorites()
		let succeeded = switch id.kind {
		case .artist: try await favorites.addArtist(artistId: intValue(of: id, kind: .artist))
		case .album: try await favorites.addAlbum(albumId: intValue(of: id, kind: .album))
		case .track: try await favorites.addTrack(trackId: intValue(of: id, kind: .track))
		case .video: try await favorites.addVideo(videoId: intValue(of: id, kind: .video))
		case .playlist: try await favorites.addPlaylist(playlistId: ownValue(of: id, kind: .playlist))
		case .mix: throw StreamingServiceError.foreignID(id)
		}
		guard succeeded else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	func removeFavorite(_ id: MediaID) async throws {
		let favorites = try favorites()
		let succeeded = switch id.kind {
		case .artist: try await favorites.removeArtist(artistId: intValue(of: id, kind: .artist))
		case .album: try await favorites.removeAlbum(albumId: intValue(of: id, kind: .album))
		case .track: try await favorites.removeTrack(trackId: intValue(of: id, kind: .track))
		case .video: try await favorites.removeVideo(videoId: intValue(of: id, kind: .video))
		case .playlist: try await favorites.removePlaylist(playlistId: ownValue(of: id, kind: .playlist))
		case .mix: throw StreamingServiceError.foreignID(id)
		}
		guard succeeded else {
			throw StreamingServiceError.requestFailed
		}
	}
}
