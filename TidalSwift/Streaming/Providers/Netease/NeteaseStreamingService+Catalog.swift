import Foundation
@preconcurrency import NeteaseCloudMusicAPI

extension NeteaseStreamingService {
	/// The only mix: the songs NetEase recommends to the user each day
	private static let dailyMixValue = "daily"
	private static let searchLimit = 30

	func artist(_ id: MediaID) async throws -> MediaArtist {
		let artistID = try intValue(of: id, kind: .artist)
		return try await call(NeteaseArtistAnswer.self) { try await client.artists(id: artistID) }.artist.media
	}

	func album(_ id: MediaID) async throws -> MediaAlbum {
		let albumID = try intValue(of: id, kind: .album)
		return try await call(NeteaseAlbumAnswer.self) { try await client.album(id: albumID) }.album.media
	}

	func track(_ id: MediaID) async throws -> MediaTrack {
		try await tracks(ids: [intValue(of: id, kind: .track)]).first.orThrow(.notFound(id))
	}

	func playlist(_ id: MediaID) async throws -> MediaPlaylist {
		let playlistID = try intValue(of: id, kind: .playlist)
		let answer = try await call(NeteasePlaylistAnswer.self) { try await client.playlistDetail(id: playlistID) }
		return answer.playlist.media(userID: userID)
	}

	func albumTracks(_ id: MediaID) async throws -> [MediaTrack] {
		let albumID = try intValue(of: id, kind: .album)
		let answer = try await call(NeteaseAlbumAnswer.self) { try await client.album(id: albumID) }
		let songIDs = (answer.songs ?? []).map(\.id)
		return try await tracks(ids: songIDs)
	}

	/// Entries are named by their track's ID, as a NetEase playlist holds each track once
	func playlistItems(_ id: MediaID) async throws -> [MediaPlaylistEntry] {
		let references = try await playlistTrackReferences(intValue(of: id, kind: .playlist))
		let datesAdded = Dictionary(
			references.compactMap { reference in NeteaseLinks.date(milliseconds: reference.at).map { (reference.id, $0) } },
			uniquingKeysWith: { first, _ in first }
		)
		return try await tracks(ids: references.map(\.id), datesAdded: datesAdded).map { track in
			MediaPlaylistEntry(id: MediaPlaylistEntry.ID(track.id.value), item: .track(track))
		}
	}

	func artistAlbums(_ id: MediaID, filter: ArtistReleaseFilter) async throws -> [MediaAlbum] {
		let artistID = try intValue(of: id, kind: .artist)
		guard filter != .appearances else {
			return []
		}
		var albums: [NeteaseAlbum] = []
		let pageSize = 100
		for page in 0..<10 {
			let answer = try await call(NeteaseArtistAlbumsAnswer.self) {
				try await client.artistAlbum(id: artistID, limit: pageSize, offset: page * pageSize)
			}
			albums += answer.hotAlbums ?? []
			guard answer.more == true else { break }
		}
		return albums.map(\.media).filter { album in
			switch filter {
			case .albums: album.kind == .album || album.kind == .compilation || album.kind == .unknown
			case .epsAndSingles: album.kind == .ep || album.kind == .single
			case .appearances: false
			}
		}
	}

	func artistTopTracks(_ id: MediaID) async throws -> [MediaTrack] {
		let artistID = try intValue(of: id, kind: .artist)
		return try await call(NeteaseSongsAnswer.self) { try await client.artistTopSong(id: artistID) }.tracks
	}

	func search(_ term: String) async throws -> MediaSearchResults {
		async let tracks = searchResult(term, type: .single)
		async let albums = searchResult(term, type: .album)
		async let artists = searchResult(term, type: .artist)
		async let playlists = searchResult(term, type: .playlist)
		let userID = userID
		return try await MediaSearchResults(
			artists: (artists.artists ?? []).map(\.media),
			albums: (albums.albums ?? []).map(\.media),
			playlists: (playlists.playlists ?? []).map { $0.media(userID: userID) },
			tracks: (tracks.songs ?? []).map { $0.media() }
		)
	}

	private func searchResult(_ term: String, type: SearchType) async throws -> NeteaseSearchAnswer.Result {
		let answer = try await call(NeteaseSearchAnswer.self) {
			try await client.cloudsearch(keywords: term, type: type, limit: Self.searchLimit)
		}
		return answer.result ?? NeteaseSearchAnswer.Result(songs: nil, albums: nil, artists: nil, playlists: nil)
	}

	func mixes() async throws -> [MediaMix] {
		[MediaMix(id: mediaID(.mix, Self.dailyMixValue), title: "Daily Recommendations", subtitle: "New every day")]
	}

	func mixTracks(_ id: MediaID) async throws -> [MediaTrack] {
		guard try ownValue(of: id, kind: .mix) == Self.dailyMixValue else {
			throw StreamingServiceError.notFound(id)
		}
		let answer = try await call(NeteaseRecommendedSongsAnswer.self) { try await client.recommendSongs() }
		return (answer.data?.dailySongs ?? []).map { $0.media() }
	}

	/// Songs similar to a track. For an artist, the artist's top tracks, as NetEase has no artist radio.
	func radio(for id: MediaID) async throws -> [MediaTrack] {
		switch id.kind {
		case .track:
			let trackID = try intValue(of: id, kind: .track)
			let answer = try await call(NeteaseSongsAnswer.self) { try await client.simiSong(id: trackID) }
			return try await tracks(ids: (answer.songs ?? []).map(\.id))
		case .artist:
			return try await artistTopTracks(id)
		default:
			throw StreamingServiceError.foreignID(id)
		}
	}

	func lyrics(for track: MediaID) async throws -> MediaLyrics {
		let trackID = try intValue(of: track, kind: .track)
		let answer = try await call(NeteaseLyricAnswer.self) { try await client.lyric(id: trackID) }
		guard answer.nolyric != true, let lrc = answer.lrc?.lyric, !lrc.isEmpty else {
			throw StreamingServiceError.notFound(track)
		}
		return NeteaseLyrics.media(lrc: lrc)
	}

	func artistBio(_ id: MediaID) async throws -> MediaArtistBio {
		let artistID = try intValue(of: id, kind: .artist)
		let answer = try await call(NeteaseArtistIntroductionAnswer.self) { try await client.artistDesc(id: artistID) }
		return try answer.media.orThrow(.notFound(id))
	}
}
