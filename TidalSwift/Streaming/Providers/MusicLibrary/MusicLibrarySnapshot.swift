import Foundation

nonisolated extension StreamingProviderID {
	static let musicLibrary: StreamingProviderID = "musicLibrary"
}

#if os(macOS)
import iTunesLibrary

/// The songs of the Music app's library that are stored on this Mac and play outside the Music app, with their albums, artists and playlists, read through iTunesLibrary.
/// Songs only in iCloud and Apple Music downloads, which are copy-protected, are left out.
/// IDs: tracks, albums and playlists use the library's persistent IDs in hex, artists their name, as the library has no artist that albums refer to.
nonisolated struct MusicLibrarySnapshot: Sendable {
	var tracks: [String: MediaTrack] = [:]
	/// Every song, most recently added first
	var trackOrder: [String] = []
	/// Every song's file
	var files: [String: URL] = [:]
	var albums: [String: MediaAlbum] = [:]
	var albumOrder: [String] = []
	var albumTracks: [String: [String]] = [:]
	var artists: [String: MediaArtist] = [:]
	var artistTracks: [String: [String]] = [:]
	var artistAlbums: [String: [String]] = [:]
	var playlists: [String: MediaPlaylist] = [:]
	var playlistOrder: [String] = []
	var playlistTracks: [String: [String]] = [:]
	var playCounts: [String: Int] = [:]
	var mediaFolder: URL?
	var loadedAt = Date.now

	static func value(_ persistentID: NSNumber) -> String {
		String(persistentID.uint64Value, radix: 16, uppercase: true)
	}

	init(library: ITLibrary) {
		mediaFolder = library.mediaFolderLocation ?? library.musicFolderLocation
		let songs = library.allMediaItems
			.filter { $0.mediaKind == .kindSong && Self.isPlayableFile($0) }
			.sorted { ($0.addedDate ?? .distantPast) > ($1.addedDate ?? .distantPast) }
		var albumsByArtistName: [String: Set<String>] = [:]
		for item in songs {
			let trackValue = Self.value(item.persistentID)
			let albumValue = Self.value(item.album.persistentID)
			let artist = Self.artist(named: item.artist?.name)
			let albumArtist = Self.artist(named: item.album.albumArtist) ?? artist
			let quality = Self.quality(of: item)

			if albums[albumValue] == nil {
				albums[albumValue] = MediaAlbum(
					id: .musicLibrary(.album, albumValue),
					title: item.album.title ?? "Unknown Album",
					kind: item.album.isCompilation ? .compilation : .unknown,
					artists: albumArtist.map { [$0] } ?? [],
					artwork: item.hasArtworkAvailable ? .providerToken(trackValue) : nil,
					releaseDate: item.releaseDate,
					trackCount: item.album.trackCount > 0 ? item.album.trackCount : nil,
					discCount: item.album.discCount > 0 ? item.album.discCount : nil
				)
				albumOrder.append(albumValue)
			}
			if albums[albumValue]?.artwork == nil, item.hasArtworkAvailable {
				albums[albumValue]?.artwork = .providerToken(trackValue)
			}
			if let quality, quality > albums[albumValue]?.bestQuality ?? .lossyLow {
				albums[albumValue]?.bestQuality = quality
			}
			let albumDuration = albums[albumValue]?.duration ?? 0
			albums[albumValue]?.duration = albumDuration + TimeInterval(item.totalTime) / 1000
			albumTracks[albumValue, default: []].append(trackValue)

			let track = MediaTrack(
				id: .musicLibrary(.track, trackValue),
				title: item.title,
				duration: TimeInterval(item.totalTime) / 1000,
				trackNumber: item.trackNumber > 0 ? item.trackNumber : nil,
				discNumber: item.album.discNumber > 0 ? item.album.discNumber : nil,
				artists: artist.map { [$0] } ?? [],
				album: albums[albumValue],
				isExplicit: item.lyricsContentRating == .explicit,
				popularity: item.playCount,
				bestQuality: quality,
				dateAdded: item.addedDate
			)
			tracks[trackValue] = track
			trackOrder.append(trackValue)
			playCounts[trackValue] = item.playCount
			files[trackValue] = item.location
			for artist in [artist, albumArtist].compactMap(\.self) {
				artists[artist.id.value] = artist
			}
			if let artist {
				artistTracks[artist.id.value, default: []].append(trackValue)
			}
			if let albumArtist {
				albumsByArtistName[albumArtist.id.value, default: []].insert(albumValue)
			}
		}
		if mediaFolder == nil {
			mediaFolder = Self.commonFolder(of: files.values)
		}
		for (value, track) in tracks {
			if let albumValue = track.album?.id.value {
				tracks[value]?.album = albums[albumValue]
			}
		}
		for (name, values) in albumsByArtistName {
			artistAlbums[name] = albumOrder.filter(values.contains)
		}
		for index in albumTracks.keys {
			albumTracks[index]?.sort { lhs, rhs in
				let lhs = tracks[lhs], rhs = tracks[rhs]
				return ((lhs?.discNumber ?? 1), (lhs?.trackNumber ?? 0)) < ((rhs?.discNumber ?? 1), (rhs?.trackNumber ?? 0))
			}
		}

		for playlist in library.allPlaylists where Self.isUserPlaylist(playlist) {
			let value = Self.value(playlist.persistentID)
			let items = playlist.items.map { Self.value($0.persistentID) }.filter { tracks[$0] != nil }
			guard !items.isEmpty else { continue }
			playlists[value] = MediaPlaylist(
				id: .musicLibrary(.playlist, value),
				title: playlist.name,
				artwork: items.lazy.compactMap { [tracks] in tracks[$0]?.album?.artwork }.first,
				trackCount: items.count,
				duration: items.reduce(0) { $0 + (tracks[$1]?.duration ?? 0) },
				isOwnedByUser: false
			)
			playlistOrder.append(value)
			playlistTracks[value] = items
		}
	}

	/// Playlists the user made, smart ones included. Leaves out folders, Genius and the library's own lists such as Music or Purchased.
	private static func isUserPlaylist(_ playlist: ITLibPlaylist) -> Bool {
		playlist.isVisible
			&& !playlist.isPrimary
			&& playlist.distinguishedKind == .kindNone
			&& (playlist.kind == .regular || playlist.kind == .smart)
	}

	/// A file on this Mac that isn't copy-protected. Apple Music downloads are encrypted HLS packages, which the library doesn't report as copy-protected.
	private static func isPlayableFile(_ item: ITLibMediaItem) -> Bool {
		guard item.locationType == .file, let location = item.location, !item.isDRMProtected else {
			return false
		}
		return location.pathExtension.lowercased() != "movpkg" && item.kind != "HLS media"
	}

	/// The library doesn't always tell its media folder. The Music app keeps songs in `<media folder>/Music/<artist>/<album>/`,
	/// in a folder named Media or iTunes Media, so it's the nearest such folder above the song files, else the deepest folder holding them all.
	private static func commonFolder(of files: some Collection<URL>) -> URL? {
		guard let first = files.first else { return nil }
		let mediaFolderNames: Set<String> = ["media", "itunes media"]
		var folder = first.deletingLastPathComponent()
		while folder.pathComponents.count > 1 {
			let name = (folder.lastPathComponent as NSString).deletingPathExtension.lowercased()
			if mediaFolderNames.contains(name), files.allSatisfy({ $0.path.hasPrefix(folder.path) }) {
				return folder
			}
			folder.deleteLastPathComponent()
		}
		var components = first.deletingLastPathComponent().pathComponents
		for file in files.dropFirst() {
			let other = file.deletingLastPathComponent().pathComponents
			let shared = zip(components, other).prefix { $0 == $1 }.count
			components.removeLast(components.count - shared)
		}
		guard components.count > 1 else { return nil }
		return URL(filePath: NSString.path(withComponents: components), directoryHint: .isDirectory)
	}

	private static func artist(named name: String?) -> MediaArtist? {
		guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
			return nil
		}
		return MediaArtist(id: .musicLibrary(.artist, name), name: name)
	}

	/// From the file's kind as the Music app names it, e.g. "Apple Lossless audio file", and its sample rate and bit rate
	private static func quality(of item: ITLibMediaItem) -> AudioQualityTier? {
		let kind = item.kind?.lowercased() ?? ""
		let isLossless = ["lossless", "aiff", "wav", "flac", "alac"].contains { kind.contains($0) }
		if isLossless {
			return item.sampleRate > 48000 ? .hiResLossless : .lossless
		}
		guard item.bitrate > 0 else { return nil }
		return item.bitrate >= 256 ? .lossyHigh : .lossyLow
	}
}

nonisolated extension MediaID {
	static func musicLibrary(_ kind: MediaKind, _ value: String) -> MediaID {
		MediaID(provider: .musicLibrary, kind: kind, value: value)
	}
}
#endif
