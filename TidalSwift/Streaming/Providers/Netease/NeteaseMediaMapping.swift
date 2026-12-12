import Foundation
import NeteaseCloudMusicAPI

nonisolated extension StreamingProviderID {
	static let netease: StreamingProviderID = "netease"
}

nonisolated extension MediaID {
	static func netease(_ kind: MediaKind, _ value: Int) -> MediaID {
		MediaID(provider: .netease, kind: kind, value: String(value))
	}
}

nonisolated enum NeteaseLinks {
	static func web(_ kind: String, _ id: Int) -> URL? {
		URL(string: "https://music.163.com/#/\(kind)?id=\(id)")
	}

	/// NetEase hands out plain HTTP addresses, which its servers also serve over HTTPS
	static func secure(_ string: String?) -> URL? {
		guard let string, !string.isEmpty else { return nil }
		if string.hasPrefix("http://") {
			return URL(string: "https://" + string.dropFirst("http://".count))
		}
		return URL(string: string)
	}

	static func date(milliseconds: Int64?) -> Date? {
		guard let milliseconds, milliseconds > 0 else { return nil }
		return Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
	}
}

extension MediaArtwork {
	/// NetEase scales its images on request, so the token is the image's URL, which ``neteaseImageURL(size:)`` asks in the size needed
	nonisolated static func neteaseImage(_ url: String?) -> MediaArtwork? {
		NeteaseLinks.secure(url).map { .providerToken($0.absoluteString) }
	}

	nonisolated func neteaseImageURL(size: Int) -> URL? {
		guard case let .providerToken(token) = self, var components = URLComponents(string: token) else {
			return bestURL(for: size)
		}
		components.queryItems = [URLQueryItem(name: "param", value: "\(size)y\(size)")]
		return components.url
	}
}

extension AudioQualityTier {
	/// From NetEase's names of its levels
	nonisolated init?(neteaseLevel level: String?) {
		switch level {
		case "standard", "higher": self = .lossyLow
		case "exhigh": self = .lossyHigh
		case "lossless": self = .lossless
		case "hires", "jymaster": self = .hiResLossless
		default: return nil
		}
	}

	var neteaseLevel: SoundQualityType {
		switch self {
		case .lossyLow: .standard
		case .lossyHigh: .exhigh
		case .lossless: .lossless
		case .hiResLossless: .hires
		}
	}
}

nonisolated extension NeteasePrivilege {
	func availability(songFee: Int?) -> MediaAvailability {
		if let st, st < 0 {
			return .unavailable
		}
		if let pl, pl > 0 {
			return .available
		}
		switch fee ?? songFee {
		case 1: return .previewOnly
		case 4: return .requiresPurchase
		default: return .unavailable
		}
	}
}

nonisolated extension NeteaseArtist {
	var media: MediaArtist {
		MediaArtist(
			id: .netease(.artist, id),
			name: name ?? "",
			artwork: .neteaseImage(picUrl ?? cover ?? img1v1Url),
			webURL: NeteaseLinks.web("artist", id)
		)
	}
}

nonisolated extension NeteaseAlbum {
	var media: MediaAlbum {
		MediaAlbum(
			id: .netease(.album, id),
			title: name ?? "",
			kind: mediaKind,
			artists: (artists ?? artist.map { [$0] } ?? []).map(\.media),
			artwork: .neteaseImage(picUrl),
			releaseDate: NeteaseLinks.date(milliseconds: publishTime),
			trackCount: size,
			copyright: company,
			webURL: NeteaseLinks.web("album", id)
		)
	}

	var mediaKind: MediaAlbumKind {
		switch type {
		case "专辑", "Album": .album
		case "EP/Single", "EP": .ep
		case "Single": .single
		case "合集", "Compilation": .compilation
		default: .unknown
		}
	}
}

nonisolated extension NeteaseSong {
	/// Bit 20 of `mark` flags explicit lyrics
	private static let explicitMark: Int64 = 1 << 20

	func media(privilege: NeteasePrivilege? = nil, dateAdded: Date? = nil) -> MediaTrack {
		let privilege = privilege ?? self.privilege
		return MediaTrack(
			id: .netease(.track, id),
			title: name,
			version: aliases.first,
			duration: TimeInterval(duration) / 1000,
			trackNumber: trackNumber,
			discNumber: discNumber,
			artists: artists.map(\.media),
			album: album?.media,
			isExplicit: (mark ?? 0) & Self.explicitMark != 0,
			availability: privilege?.availability(songFee: fee) ?? .available,
			bestQuality: AudioQualityTier(neteaseLevel: privilege?.maxBrLevel),
			hasSpatialAudio: privilege?.maxBrLevel == "sky",
			dateAdded: dateAdded,
			webURL: NeteaseLinks.web("song", id)
		)
	}
}

nonisolated extension NeteaseSongsAnswer {
	/// The songs with their privileges, which NetEase lists apart
	var tracks: [MediaTrack] {
		let privileges = Dictionary((privileges ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
		return (songs ?? []).map { $0.media(privilege: privileges[$0.id]) }
	}
}

nonisolated extension NeteasePlaylist {
	func media(userID: Int?) -> MediaPlaylist {
		let creatorID = creator?.userId ?? userId
		return MediaPlaylist(
			id: .netease(.playlist, id),
			title: name ?? "",
			description: description,
			creatorName: creator?.nickname,
			artwork: .neteaseImage(coverImgUrl),
			trackCount: trackCount ?? trackIds?.count ?? 0,
			created: NeteaseLinks.date(milliseconds: createTime),
			lastUpdated: NeteaseLinks.date(milliseconds: updateTime),
			isPublic: privacy == 0,
			isOwnedByUser: userID != nil && creatorID == userID,
			webURL: NeteaseLinks.web("playlist", id)
		)
	}
}

nonisolated extension NeteaseAccountAnswer {
	var media: MediaAccount? {
		guard let profile else { return nil }
		let isVIP = (account?.vipType ?? 0) > 0
		return MediaAccount(
			id: String(profile.userId),
			displayName: profile.nickname ?? "NetEase",
			artwork: .neteaseImage(profile.avatarUrl),
			subscription: isVIP ? "VIP" : "Free",
			bestQuality: isVIP ? .hiResLossless : .lossyHigh
		)
	}
}

nonisolated extension NeteaseArtistIntroductionAnswer {
	var media: MediaArtistBio? {
		let sections = (introduction ?? []).compactMap { section -> String? in
			let text = [section.ti, section.txt].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
			return text.isEmpty ? nil : text
		}
		let text = ([briefDesc].compactMap { $0 }.filter { !$0.isEmpty } + sections).joined(separator: "\n\n")
		return text.isEmpty ? nil : MediaArtistBio(text: text, source: "NetEase Cloud Music")
	}
}

nonisolated enum NeteaseLyrics {
	/// Reads LRC: lines like `[01:02.34]text`, some with several times, and tags like `[ar:…]` that it skips
	static func media(lrc: String) -> MediaLyrics {
		var lines: [MediaLyricsLine] = []
		var plainLines: [String] = []
		for rawLine in lrc.components(separatedBy: .newlines) {
			var rest = Substring(rawLine)
			var times: [TimeInterval] = []
			while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
				if let time = time(of: rest[rest.index(after: rest.startIndex)..<close]) {
					times.append(time)
				}
				rest = rest[rest.index(after: close)...]
			}
			let text = rest.trimmingCharacters(in: .whitespaces)
			if rawLine.hasPrefix("{") || (times.isEmpty && rawLine.hasPrefix("[")) {
				continue
			}
			plainLines.append(text)
			lines += times.map { MediaLyricsLine(time: $0, text: text) }
		}
		return MediaLyrics(
			text: plainLines.joined(separator: "\n").trimmingCharacters(in: .newlines),
			syncedLines: lines.isEmpty ? nil : lines.sorted { $0.time < $1.time },
			source: "NetEase Cloud Music"
		)
	}

	private static func time(of tag: Substring) -> TimeInterval? {
		let parts = tag.split(separator: ":")
		guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else {
			return nil
		}
		return minutes * 60 + seconds
	}
}
