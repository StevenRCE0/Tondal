import Foundation

nonisolated enum ArtistReleaseFilter: Sendable {
	case albums
	case epsAndSingles
	/// Albums of other artists the artist appears on
	case appearances
}

/// Reading the provider's catalog. Every service implements the first block. The rest belongs to a capability and may keep its default.
protocol StreamingCatalog: AnyObject {
	func artist(_ id: MediaID) async throws -> MediaArtist
	func album(_ id: MediaID) async throws -> MediaAlbum
	func track(_ id: MediaID) async throws -> MediaTrack
	func playlist(_ id: MediaID) async throws -> MediaPlaylist
	func albumTracks(_ id: MediaID) async throws -> [MediaTrack]
	func playlistItems(_ id: MediaID) async throws -> [MediaPlaylistEntry]
	func artistAlbums(_ id: MediaID, filter: ArtistReleaseFilter) async throws -> [MediaAlbum]
	func artistTopTracks(_ id: MediaID) async throws -> [MediaTrack]
	func search(_ term: String) async throws -> MediaSearchResults
	
	/// ``StreamingCapabilities/videos``
	func video(_ id: MediaID) async throws -> MediaVideo
	/// ``StreamingCapabilities/videos``
	func artistVideos(_ id: MediaID) async throws -> [MediaVideo]
	/// ``StreamingCapabilities/mixes``
	func mixes() async throws -> [MediaMix]
	/// ``StreamingCapabilities/mixes``
	func mixTracks(_ id: MediaID) async throws -> [MediaTrack]
	/// Recent releases of the artists in the user's library, ``StreamingCapabilities/newReleases``
	func newReleases(includeEPs: Bool) async throws -> [MediaAlbum]
	/// Tracks similar to a track or artist, ``StreamingCapabilities/radio``
	func radio(for id: MediaID) async throws -> [MediaTrack]
	/// ``StreamingCapabilities/lyrics``
	func lyrics(for track: MediaID) async throws -> MediaLyrics
	/// Credits of a track or album, ``StreamingCapabilities/credits``
	func credits(for id: MediaID) async throws -> [MediaCredit]
	/// ``StreamingCapabilities/artistBios``
	func artistBio(_ id: MediaID) async throws -> MediaArtistBio
}

extension StreamingCatalog {
	func video(_ id: MediaID) async throws -> MediaVideo {
		throw StreamingServiceError.unsupported(.videos)
	}
	
	func artistVideos(_ id: MediaID) async throws -> [MediaVideo] {
		throw StreamingServiceError.unsupported(.videos)
	}
	
	func mixes() async throws -> [MediaMix] {
		throw StreamingServiceError.unsupported(.mixes)
	}
	
	func mixTracks(_ id: MediaID) async throws -> [MediaTrack] {
		throw StreamingServiceError.unsupported(.mixes)
	}
	
	func newReleases(includeEPs: Bool) async throws -> [MediaAlbum] {
		throw StreamingServiceError.unsupported(.newReleases)
	}
	
	func radio(for id: MediaID) async throws -> [MediaTrack] {
		throw StreamingServiceError.unsupported(.radio)
	}
	
	func lyrics(for track: MediaID) async throws -> MediaLyrics {
		throw StreamingServiceError.unsupported(.lyrics)
	}
	
	func credits(for id: MediaID) async throws -> [MediaCredit] {
		throw StreamingServiceError.unsupported(.credits)
	}
	
	func artistBio(_ id: MediaID) async throws -> MediaArtistBio {
		throw StreamingServiceError.unsupported(.artistBios)
	}
}
