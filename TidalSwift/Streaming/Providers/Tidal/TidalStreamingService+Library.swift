import Foundation
import TidalSwiftLib

extension TidalStreamingService {
	/// Newest first, each with when it was added
	func libraryArtists() async throws -> [MediaArtist] {
		try await favorites().artists(order: .dateAdded, orderDirection: .descending).orThrow().mappedInBackground { favorite in
			var artist = favorite.item.media
			artist.dateAdded = favorite.created
			return artist
		}
	}
	
	func libraryAlbums() async throws -> [MediaAlbum] {
		try await favorites().albums(order: .dateAdded, orderDirection: .descending).orThrow().mappedInBackground { favorite in
			var album = favorite.item.media
			album.dateAdded = favorite.created
			return album
		}
	}
	
	func libraryTracks() async throws -> [MediaTrack] {
		let favorites = try await favorites().tracks(order: .dateAdded, orderDirection: .descending).orThrow()
		remember(favorites.map(\.item))
		return await favorites.mappedInBackground { favorite in
			var track = favorite.item.media
			track.dateAdded = favorite.created
			return track
		}
	}
	
	func libraryVideos() async throws -> [MediaVideo] {
		try await favorites().videos(order: .dateAdded, orderDirection: .descending).orThrow().mappedInBackground { favorite in
			var video = favorite.item.media
			video.dateAdded = favorite.created
			return video
		}
	}
	
	func libraryPlaylists() async throws -> [MediaPlaylist] {
		let userId = await session.userId
		return try await favorites().playlists(order: .dateAdded, orderDirection: .descending).orThrow().mappedInBackground { favorite in
			var playlist = favorite.playlist.media(userId: userId)
			playlist.dateAdded = favorite.created
			return playlist
		}
	}
	
	func isInLibrary(_ id: MediaID) async throws -> Bool {
		let favorites = try await favorites()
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
	
	func addToLibrary(_ id: MediaID) async throws {
		let favorites = try await favorites()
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
	
	func removeFromLibrary(_ id: MediaID) async throws {
		let favorites = try await favorites()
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
