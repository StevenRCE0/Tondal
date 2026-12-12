import Foundation

// The parts of NetEase Cloud Music's answers the service reads. Fields are optional where the endpoints differ.

nonisolated struct NeteaseArtist: Decodable, Sendable {
	let id: Int
	let name: String?
	let picUrl: String?
	let img1v1Url: String?
	let cover: String?
	let briefDesc: String?
}

nonisolated struct NeteaseAlbum: Decodable, Sendable {
	let id: Int
	let name: String?
	let picUrl: String?
	let artist: NeteaseArtist?
	let artists: [NeteaseArtist]?
	/// Milliseconds since 1970
	let publishTime: Int64?
	/// The number of tracks
	let size: Int?
	let company: String?
	/// Like "专辑", "EP/Single" or "Single"
	let type: String?
	let description: String?
}

nonisolated struct NeteasePrivilege: Decodable, Sendable {
	let id: Int
	/// 0 and 8 free, 1 needs VIP, 4 needs the album bought
	let fee: Int?
	/// Below 0 if the track can't be streamed at all
	let st: Int?
	/// The best bit rate the account may stream, 0 if none
	let pl: Int?
	/// Like "exhigh", "lossless" or "hires"
	let maxBrLevel: String?
}

/// A song in either of the two shapes NetEase answers with: `ar`, `al` and `dt` in newer endpoints, `artists`, `album` and `duration` in older ones
nonisolated struct NeteaseSong: Decodable, Sendable {
	let id: Int
	let name: String
	let artists: [NeteaseArtist]
	let album: NeteaseAlbum?
	/// In milliseconds
	let duration: Int
	let trackNumber: Int?
	let discNumber: Int?
	let fee: Int?
	let mark: Int64?
	let aliases: [String]
	let privilege: NeteasePrivilege?

	private enum CodingKeys: String, CodingKey {
		case id, name, ar, artists, al, album, dt, duration, no, cd, fee, mark, alia, privilege
	}

	init(from decoder: any Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		id = try container.decode(Int.self, forKey: .id)
		name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
		artists = try container.decodeIfPresent([NeteaseArtist].self, forKey: .ar)
			?? container.decodeIfPresent([NeteaseArtist].self, forKey: .artists)
			?? []
		album = try container.decodeIfPresent(NeteaseAlbum.self, forKey: .al)
			?? container.decodeIfPresent(NeteaseAlbum.self, forKey: .album)
		duration = try container.decodeIfPresent(Int.self, forKey: .dt)
			?? container.decodeIfPresent(Int.self, forKey: .duration)
			?? 0
		trackNumber = try? container.decodeIfPresent(Int.self, forKey: .no)
		if let disc = try? container.decodeIfPresent(String.self, forKey: .cd) {
			discNumber = Int(disc.prefix { $0.isNumber })
		} else {
			discNumber = try? container.decodeIfPresent(Int.self, forKey: .cd)
		}
		fee = try? container.decodeIfPresent(Int.self, forKey: .fee)
		mark = try? container.decodeIfPresent(Int64.self, forKey: .mark)
		aliases = (try? container.decodeIfPresent([String].self, forKey: .alia)) ?? []
		privilege = try? container.decodeIfPresent(NeteasePrivilege.self, forKey: .privilege)
	}
}

nonisolated struct NeteaseUser: Decodable, Sendable {
	let userId: Int
	let nickname: String?
	let avatarUrl: String?
}

nonisolated struct NeteaseTrackReference: Decodable, Sendable {
	let id: Int
	/// When the track was added, in milliseconds since 1970
	let at: Int64?
}

nonisolated struct NeteasePlaylist: Decodable, Sendable {
	let id: Int
	let name: String?
	let coverImgUrl: String?
	let description: String?
	let creator: NeteaseUser?
	let userId: Int?
	let trackCount: Int?
	let createTime: Int64?
	let updateTime: Int64?
	/// 0 public, 10 private
	let privacy: Int?
	let trackIds: [NeteaseTrackReference]?
}

// MARK: - Answers

nonisolated struct NeteaseSongsAnswer: Decodable, Sendable {
	let songs: [NeteaseSong]?
	let privileges: [NeteasePrivilege]?
}

nonisolated struct NeteasePlaylistAnswer: Decodable, Sendable {
	let playlist: NeteasePlaylist
}

nonisolated struct NeteaseCreatedPlaylistAnswer: Decodable, Sendable {
	let id: Int?
	let playlist: NeteasePlaylist?
}

nonisolated struct NeteaseAlbumAnswer: Decodable, Sendable {
	let album: NeteaseAlbum
	let songs: [NeteaseSong]?
}

nonisolated struct NeteaseArtistAnswer: Decodable, Sendable {
	let artist: NeteaseArtist
}

nonisolated struct NeteaseArtistAlbumsAnswer: Decodable, Sendable {
	let hotAlbums: [NeteaseAlbum]?
	let more: Bool?
}

nonisolated struct NeteaseArtistIntroductionAnswer: Decodable, Sendable {
	struct Section: Decodable, Sendable {
		let ti: String?
		let txt: String?
	}

	let briefDesc: String?
	let introduction: [Section]?
}

nonisolated struct NeteaseSublistAnswer<Item: Decodable & Sendable>: Decodable, Sendable {
	let data: [Item]?
	let hasMore: Bool?
}

nonisolated struct NeteaseUserPlaylistsAnswer: Decodable, Sendable {
	let playlist: [NeteasePlaylist]?
	let more: Bool?
}

nonisolated struct NeteaseAccountAnswer: Decodable, Sendable {
	struct Account: Decodable, Sendable {
		let id: Int
		let vipType: Int?
	}

	let account: Account?
	let profile: NeteaseUser?
}

nonisolated struct NeteaseLikeListAnswer: Decodable, Sendable {
	let ids: [Int]?
}

nonisolated struct NeteaseSearchAnswer: Decodable, Sendable {
	struct Result: Decodable, Sendable {
		let songs: [NeteaseSong]?
		let albums: [NeteaseAlbum]?
		let artists: [NeteaseArtist]?
		let playlists: [NeteasePlaylist]?
	}

	let result: Result?
}

nonisolated struct NeteaseSongURLAnswer: Decodable, Sendable {
	struct SongURL: Decodable, Sendable {
		struct FreeTrial: Decodable, Sendable {
			let start: Int?
			let end: Int?
		}

		let id: Int
		let url: String?
		/// Like "mp3" or "flac"
		let type: String?
		let level: String?
		/// In Hz, where NetEase tells
		let sr: Int?
		/// Set if the URL only plays an excerpt
		let freeTrialInfo: FreeTrial?
	}

	let data: [SongURL]?
}

nonisolated struct NeteaseLyricAnswer: Decodable, Sendable {
	struct Lyric: Decodable, Sendable {
		let lyric: String?
	}

	let lrc: Lyric?
	let nolyric: Bool?
}

nonisolated struct NeteaseRecommendedSongsAnswer: Decodable, Sendable {
	struct Recommendation: Decodable, Sendable {
		let dailySongs: [NeteaseSong]?
	}

	let data: Recommendation?
}
