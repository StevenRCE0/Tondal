import Foundation
import TidalSwiftLib

extension TidalStreamingService {
	func artist(_ id: MediaID) async throws -> MediaArtist {
		try await session.artist(artistId: intValue(of: id, kind: .artist)).orThrow(.notFound(id)).media
	}
	
	func album(_ id: MediaID) async throws -> MediaAlbum {
		try await session.album(albumId: intValue(of: id, kind: .album)).orThrow(.notFound(id)).media
	}
	
	func track(_ id: MediaID) async throws -> MediaTrack {
		try await session.track(trackId: intValue(of: id, kind: .track)).orThrow(.notFound(id)).media
	}
	
	func playlist(_ id: MediaID) async throws -> MediaPlaylist {
		try await session.playlist(playlistId: ownValue(of: id, kind: .playlist)).orThrow(.notFound(id)).media(userId: session.userId)
	}
	
	func video(_ id: MediaID) async throws -> MediaVideo {
		try await session.video(videoId: intValue(of: id, kind: .video)).orThrow(.notFound(id)).media
	}
	
	func albumTracks(_ id: MediaID) async throws -> [MediaTrack] {
		try await media(session.albumTracks(albumId: intValue(of: id, kind: .album)).orThrow())
	}
	
	func playlistItems(_ id: MediaID) async throws -> [MediaPlaylistEntry] {
		let items = try await session.playlistItems(playlistId: ownValue(of: id, kind: .playlist)).orThrow()
		remember(items.compactMap(\.track))
		return await items.mappedInBackground(\.entry)
	}
	
	func artistAlbums(_ id: MediaID, filter: ArtistReleaseFilter) async throws -> [MediaAlbum] {
		let artistId = try intValue(of: id, kind: .artist)
		let tidalFilter: Session.ArtistAlbumFilter? = switch filter {
		case .albums: nil
		case .epsAndSingles: .epsAndSingles
		case .appearances: .appearances
		}
		return try await session.artistAlbums(artistId: artistId, filter: tidalFilter).orThrow().map(\.media)
	}
	
	func artistTopTracks(_ id: MediaID) async throws -> [MediaTrack] {
		try await media(session.artistTopTracks(artistId: intValue(of: id, kind: .artist), limit: 30, offset: 0).orThrow())
	}
	
	func artistVideos(_ id: MediaID) async throws -> [MediaVideo] {
		try await session.artistVideos(artistId: intValue(of: id, kind: .artist)).orThrow().map(\.media)
	}
	
	func search(_ term: String) async throws -> MediaSearchResults {
		let response = try await session.search(for: term).orThrow()
		remember(response.tracks)
		return await response.media(userId: session.userId)
	}
	
	func mixes() async throws -> [MediaMix] {
		try await session.mixes().orThrow().map(\.media)
	}
	
	func mixTracks(_ id: MediaID) async throws -> [MediaTrack] {
		try await media(session.mixPlaylistTracks(mixId: ownValue(of: id, kind: .mix)).orThrow())
	}
	
	func newReleases(includeEPs: Bool) async throws -> [MediaAlbum] {
		try await session.helpers.newReleasesFromFavoriteArtists(number: 40, includeEps: includeEPs).orThrow().map(\.media)
	}
	
	func radio(for id: MediaID) async throws -> [MediaTrack] {
		let tracks: [Track]? = switch id.kind {
		case .track: try await session.trackRadio(trackId: intValue(of: id, kind: .track))
		case .artist: try await session.artistRadio(artistId: intValue(of: id, kind: .artist))
		default: throw StreamingServiceError.foreignID(id)
		}
		return try await media(tracks.orThrow())
	}
	
	func lyrics(for track: MediaID) async throws -> MediaLyrics {
		try await session.lyrics(trackId: intValue(of: track, kind: .track)).orThrow(.notFound(track)).media
	}
	
	func credits(for id: MediaID) async throws -> [MediaCredit] {
		let credits: [Credit]? = switch id.kind {
		case .track: try await session.trackCredits(trackId: intValue(of: id, kind: .track))
		case .album: try await session.albumCredits(albumId: intValue(of: id, kind: .album))
		default: throw StreamingServiceError.foreignID(id)
		}
		return try credits.orThrow().map(\.media)
	}
	
	func artistBio(_ id: MediaID) async throws -> MediaArtistBio {
		let artist = try await session.artist(artistId: intValue(of: id, kind: .artist)).orThrow(.notFound(id))
		return try await artist.bio(session: session).orThrow(.notFound(id)).media
	}
}
