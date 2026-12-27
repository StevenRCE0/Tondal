import Foundation
import TidalSwiftLib

nonisolated extension StreamingProviderID {
	static let tidal: StreamingProviderID = "tidal"
}

nonisolated extension MediaID {
	static func tidal(_ kind: MediaKind, _ value: Int) -> MediaID {
		MediaID(provider: .tidal, kind: kind, value: String(value))
	}
	
	static func tidal(_ kind: MediaKind, _ value: String) -> MediaID {
		MediaID(provider: .tidal, kind: kind, value: value)
	}
}

nonisolated extension AudioQualityTier {
	init(_ quality: AudioQuality) {
		switch quality {
		case .max: self = .hiResLossless
		case .high: self = .lossless
		case .medium: self = .lossyHigh
		case .low: self = .lossyLow
		}
	}
}

nonisolated extension AudioQuality {
	init(_ tier: AudioQualityTier) {
		switch tier {
		case .hiResLossless: self = .max
		case .lossless: self = .high
		case .lossyHigh: self = .medium
		case .lossyLow: self = .low
		}
	}
}

nonisolated extension MediaArtwork {
	private static let fixedSizeSeparator = "@"
	
	static func tidalImage(_ imageId: String?) -> MediaArtwork? {
		imageId.map { .providerToken($0) }
	}
	
	/// Tidal only serves some images, like non-square playlist covers, at one size
	static func tidalImage(_ imageId: String, width: Int, height: Int) -> MediaArtwork {
		.providerToken("\(imageId)\(fixedSizeSeparator)\(width)x\(height)")
	}
	
	func tidalImageURL(session: Session, size: Int) -> URL? {
		guard case let .providerToken(token) = self else {
			return bestURL(for: size)
		}
		let parts = token.components(separatedBy: Self.fixedSizeSeparator)
		guard parts.count == 2 else {
			return session.imageUrl(imageId: token, resolution: size)
		}
		let dimensions = parts[1].split(separator: "x").compactMap { Int($0) }
		guard dimensions.count == 2 else {
			return nil
		}
		return session.imageUrl(imageId: parts[0], resolution: dimensions[0], resolutionY: dimensions[1])
	}
}

nonisolated extension Artist {
	var streamingID: MediaID {
		.tidal(.artist, id)
	}
	
	var media: MediaArtist {
		MediaArtist(id: streamingID, name: name, artwork: .tidalImage(picture), role: type, popularity: popularity, webURL: url)
	}
}

nonisolated extension Album {
	var streamingID: MediaID {
		.tidal(.album, id)
	}
	
	var media: MediaAlbum {
		MediaAlbum(
			id: streamingID,
			title: title,
			version: version,
			kind: mediaKind,
			artists: (artists ?? artist.map { [$0] } ?? []).map(\.media),
			artwork: .tidalImage(cover),
			releaseDate: releaseDate,
			trackCount: numberOfTracks,
			discCount: numberOfVolumes,
			duration: duration.map(TimeInterval.init),
			isExplicit: explicit ?? false,
			availability: streamReady == true ? .available : .unavailable,
			bestQuality: hasHiRes ? .hiResLossless : audioQuality.map(AudioQualityTier.init),
			hasSpatialAudio: audioModes?.contains(.dolbyAtmos) ?? false,
			copyright: copyright,
			popularity: popularity,
			webURL: url
		)
	}
	
	private var mediaKind: MediaAlbumKind {
		if isCompilation {
			return .compilation
		}
		switch type?.uppercased() {
		case "ALBUM": return .album
		case "EP": return .ep
		case "SINGLE": return .single
		default: return .unknown
		}
	}
}

nonisolated extension Track {
	var streamingID: MediaID {
		.tidal(.track, id)
	}
	
	var media: MediaTrack {
		MediaTrack(
			id: streamingID,
			title: title,
			version: version,
			duration: TimeInterval(duration),
			trackNumber: trackNumber,
			discNumber: volumeNumber,
			artists: artists.map(\.media),
			album: album.media,
			isExplicit: explicit,
			availability: isPlayable ? .available : .unavailable,
			isrc: isrc,
			popularity: popularity,
			bestQuality: hasHiRes ? .hiResLossless : audioQuality.map(AudioQualityTier.init),
			hasSpatialAudio: hasDolbyAtmos,
			isSpatialAudioOnly: hasDolbyAtmos && !hasStereo,
			replayGain: replayGain,
			peak: peak,
			dateAdded: dateAdded,
			webURL: url
		)
	}
}

nonisolated extension Video {
	var streamingID: MediaID {
		.tidal(.video, id)
	}
	
	var media: MediaVideo {
		MediaVideo(
			id: streamingID,
			title: title,
			duration: TimeInterval(duration),
			artists: artists.map(\.media),
			artwork: .tidalImage(imageId),
			releaseDate: releaseDate,
			isExplicit: explicit,
			availability: streamReady && allowStreaming ? .available : .unavailable,
			quality: quality,
			popularity: popularity,
			dateAdded: dateAdded
		)
	}
}

nonisolated extension Playlist {
	var streamingID: MediaID {
		.tidal(.playlist, uuid)
	}
	
	func media(userId: Int?) -> MediaPlaylist {
		MediaPlaylist(
			id: streamingID,
			title: title,
			description: description,
			creatorName: creator.name,
			kind: type == .editorial ? .editorial : type == .artist ? .artist : .user,
			artwork: squareImage.map { .providerToken($0) } ?? image.map { .tidalImage($0, width: 480, height: 320) },
			trackCount: numberOfTracks,
			videoCount: numberOfVideos,
			duration: TimeInterval(duration),
			created: created,
			lastUpdated: lastUpdated,
			isPublic: publicPlaylist,
			popularity: popularity,
			isOwnedByUser: userId != nil && creator.id == userId,
			webURL: url
		)
	}
}

nonisolated extension PlaylistItem {
	/// The entry's UUID, which Tidal edits entries by
	var entryID: MediaPlaylistEntry.ID {
		MediaPlaylistEntry.ID(id)
	}
	
	var entry: MediaPlaylistEntry {
		MediaPlaylistEntry(id: entryID, item: media)
	}
	
	var media: MediaPlaylistItem {
		switch self {
		case let .track(track): .track(track.media)
		case let .video(video): .video(video.media)
		}
	}
}

nonisolated extension MixesItem {
	var streamingID: MediaID {
		.tidal(.mix, id)
	}
	
	var media: MediaMix {
		let variants = [images?.small, images?.medium, images?.large]
			.compactMap { $0 }
			.map { MediaArtworkVariant(width: $0.width, url: $0.url) }
		return MediaMix(id: streamingID, title: title, subtitle: subTitle, artwork: variants.isEmpty ? nil : .variants(variants))
	}
}

nonisolated extension SearchResponse {
	func media(userId: Int?) -> MediaSearchResults {
		MediaSearchResults(
			artists: artists.map(\.media),
			albums: albums.map(\.media),
			playlists: playlists.map { $0.media(userId: userId) },
			tracks: tracks.map(\.media),
			videos: videos.map(\.media),
			topHit: topHit?.streamingID
		)
	}
}

nonisolated extension TopHit {
	var streamingID: MediaID? {
		let kind: MediaKind? = switch type.uppercased() {
		case "ARTISTS": .artist
		case "ALBUMS": .album
		case "TRACKS": .track
		case "VIDEOS": .video
		case "PLAYLISTS": .playlist
		default: nil
		}
		guard let kind else {
			return nil
		}
		if let uuid = value.uuid {
			return .tidal(kind, uuid)
		}
		return value.id.map { .tidal(kind, $0) }
	}
}

nonisolated extension Lyrics {
	var media: MediaLyrics {
		MediaLyrics(
			text: lyrics,
			syncedLines: syncedLines?.map { MediaLyricsLine(time: $0.time, text: $0.text) },
			isRightToLeft: isRightToLeft ?? false,
			source: lyricsProvider
		)
	}
}

nonisolated extension Credit {
	var media: MediaCredit {
		MediaCredit(role: type, contributors: contributors.map { MediaContributor(name: $0.name, artistID: $0.id.map { .tidal(.artist, $0) }) })
	}
}

nonisolated extension ArtistBio {
	var media: MediaArtistBio {
		MediaArtistBio(text: text, source: source, lastUpdated: lastUpdated)
	}
}

nonisolated extension User {
	func media(subscription: Subscription?) -> MediaAccount {
		let fullName = [firstName, lastName].compactMap { $0 }.joined(separator: " ")
		return MediaAccount(
			id: String(id),
			displayName: fullName.isEmpty ? username : fullName,
			email: email,
			countryCode: countryCode,
			artwork: .tidalImage(picture),
			subscription: subscription?.subscription.type,
			bestQuality: subscription.flatMap { AudioQuality(rawValue: $0.highestSoundQuality) }.map(AudioQualityTier.init)
		)
	}
}
