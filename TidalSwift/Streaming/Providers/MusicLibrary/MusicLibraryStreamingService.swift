#if os(macOS)
import AppKit
import AVFoundation
import Foundation
import iTunesLibrary
import OSLog

nonisolated private let logger = Logger(category: "MusicLibraryStreamingService")

/// The Music app's library on this Mac, read through iTunesLibrary. Read-only: it browses and plays, but changes nothing in the library.
///
/// It holds only songs stored as files on this Mac that aren't copy-protected, see ``MusicLibrarySnapshot``.
/// The sandbox lets the app read ~/Music, so songs elsewhere, e.g. on an external drive, are listed but only play once the user picks their folder, see ``MusicLibraryMediaFolder``.
final class MusicLibraryStreamingService: StreamingService {
	static let descriptor = StreamingProviderDescriptor(
		id: .musicLibrary,
		displayName: "Music Library",
		iconSystemName: "music.note.house",
		capabilities: [.library],
		qualities: AudioQualityTier.allCases,
		loginMethods: [.localAccess]
	)

	var descriptor: StreamingProviderDescriptor {
		Self.descriptor
	}

	/// How long a loaded library is used before it's read again
	private static let snapshotLifetime: TimeInterval = 60
	private static let accountID = "music-library"

	private let credentials: AccountCredentials
	private let reader = MusicLibraryReader()
	let mediaFolder: MusicLibraryMediaFolder
	private var snapshot: MusicLibrarySnapshot?
	private(set) var isLoggedIn = false

	private enum CredentialName {
		static let isConnected = "isConnected"
	}

	init(credentials: AccountCredentials) {
		self.credentials = credentials
		mediaFolder = MusicLibraryMediaFolder(storage: AccountStorage(accountID: credentials.accountID, isLegacy: false))
	}

	/// Reads the library, which asks the user to let the app access it the first time, and remembers that the account uses it
	func connect() async throws {
		snapshot = try await reader.load()
		isLoggedIn = true
		persistSession()
	}

	/// The library, read again once it's older than ``snapshotLifetime``
	func currentSnapshot() async throws -> MusicLibrarySnapshot {
		guard isLoggedIn else {
			throw StreamingServiceError.notLoggedIn
		}
		if let snapshot, Date.now.timeIntervalSince(snapshot.loadedAt) < Self.snapshotLifetime {
			return snapshot
		}
		let snapshot = try await reader.load()
		self.snapshot = snapshot
		return snapshot
	}

	/// Reads the Music library again now, rather than once the snapshot is older than ``snapshotLifetime``
	func syncLibrary() async throws {
		guard isLoggedIn else {
			throw StreamingServiceError.notLoggedIn
		}
		snapshot = try await reader.load()
	}

	/// Looks for the songs in `url` from now on, which must hold at least one of them
	func setMediaFolder(to url: URL) async throws {
		let snapshot = try await currentSnapshot()
		if !snapshot.files.isEmpty, await !MusicLibraryMediaFolder.containsSongs(of: snapshot, in: url) {
			throw MusicLibraryMediaFolder.Problem.noSongs
		}
		try mediaFolder.select(url)
	}

	// MARK: - Authentication

	func restoreSession() -> Bool {
		do {
			isLoggedIn = try credentials.value(for: CredentialName.isConnected) != nil
		} catch {
			logger.error("Couldn't read whether the Music library is connected: \(error.localizedDescription, privacy: .public)")
		}
		return isLoggedIn
	}

	func persistSession() {
		guard isLoggedIn else { return }
		do {
			try credentials.setValue(Data([1]), for: CredentialName.isConnected)
		} catch {
			logger.error("Couldn't save that the Music library is connected: \(error.localizedDescription, privacy: .public)")
		}
	}

	func refreshCredentialsIfNeeded() async throws {
		guard isLoggedIn else {
			throw StreamingServiceError.notLoggedIn
		}
	}

	func logout() {
		isLoggedIn = false
		snapshot = nil
		reader.discardArtwork()
		mediaFolder.reset()
		do {
			try credentials.setValue(nil, for: CredentialName.isConnected)
		} catch {
			logger.error("Couldn't forget the Music library: \(error.localizedDescription, privacy: .public)")
		}
	}

	func account() async throws -> MediaAccount {
		let snapshot = try await currentSnapshot()
		return MediaAccount(
			id: Self.accountID,
			displayName: descriptor.displayName,
			bestQuality: snapshot.tracks.values.compactMap(\.bestQuality).max()
		)
	}

	// MARK: - Catalog

	func artist(_ id: MediaID) async throws -> MediaArtist {
		let snapshot = try await currentSnapshot()
		return try snapshot.artists[ownValue(of: id, kind: .artist)].orThrow(.notFound(id))
	}

	func album(_ id: MediaID) async throws -> MediaAlbum {
		let snapshot = try await currentSnapshot()
		return try snapshot.albums[ownValue(of: id, kind: .album)].orThrow(.notFound(id))
	}

	func track(_ id: MediaID) async throws -> MediaTrack {
		let snapshot = try await currentSnapshot()
		return try snapshot.tracks[ownValue(of: id, kind: .track)].orThrow(.notFound(id))
	}

	func playlist(_ id: MediaID) async throws -> MediaPlaylist {
		let snapshot = try await currentSnapshot()
		return try snapshot.playlists[ownValue(of: id, kind: .playlist)].orThrow(.notFound(id))
	}

	func albumTracks(_ id: MediaID) async throws -> [MediaTrack] {
		let snapshot = try await currentSnapshot()
		let values = try snapshot.albumTracks[ownValue(of: id, kind: .album)].orThrow(.notFound(id))
		return values.compactMap { snapshot.tracks[$0] }
	}

	/// A playlist lists only its songs on this Mac, and holds a song once per entry, so an entry's ID is its position, valid until the library changes
	func playlistItems(_ id: MediaID) async throws -> [MediaPlaylistEntry] {
		let snapshot = try await currentSnapshot()
		let values = try snapshot.playlistTracks[ownValue(of: id, kind: .playlist)].orThrow(.notFound(id))
		return values.enumerated().compactMap { index, value in
			snapshot.tracks[value].map { MediaPlaylistEntry(id: .init(String(index)), item: .track($0)) }
		}
	}

	/// The library doesn't tell albums from EPs and singles, so everything is under ``ArtistReleaseFilter/albums``,
	/// and appearances are the albums of other artists with a song of this one
	func artistAlbums(_ id: MediaID, filter: ArtistReleaseFilter) async throws -> [MediaAlbum] {
		let snapshot = try await currentSnapshot()
		let name = try ownValue(of: id, kind: .artist)
		let own = snapshot.artistAlbums[name] ?? []
		switch filter {
		case .albums:
			return own.compactMap { snapshot.albums[$0] }
		case .epsAndSingles:
			return []
		case .appearances:
			let ownSet = Set(own)
			var seen = Set<String>()
			return (snapshot.artistTracks[name] ?? [])
				.compactMap { snapshot.tracks[$0]?.album }
				.filter { !ownSet.contains($0.id.value) && seen.insert($0.id.value).inserted }
				.compactMap { snapshot.albums[$0.id.value] }
		}
	}

	/// The artist's most played songs in this library
	func artistTopTracks(_ id: MediaID) async throws -> [MediaTrack] {
		let snapshot = try await currentSnapshot()
		let values = snapshot.artistTracks[try ownValue(of: id, kind: .artist)] ?? []
		return values
			.sorted { (snapshot.playCounts[$0] ?? 0) > (snapshot.playCounts[$1] ?? 0) }
			.prefix(20)
			.compactMap { snapshot.tracks[$0] }
	}

	func search(_ term: String) async throws -> MediaSearchResults {
		let snapshot = try await currentSnapshot()
		let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !term.isEmpty else { return .empty }
		func matches(_ text: String?) -> Bool {
			text?.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
		}
		let limit = 50
		var results = MediaSearchResults()
		results.artists = Array(snapshot.artists.values.filter { matches($0.name) }.sorted { $0.name < $1.name }.prefix(limit))
		results.albums = Array(snapshot.albumOrder.lazy.compactMap { snapshot.albums[$0] }.filter { matches($0.title) }.prefix(limit))
		results.playlists = Array(snapshot.playlistOrder.lazy.compactMap { snapshot.playlists[$0] }.filter { matches($0.title) }.prefix(limit))
		results.tracks = Array(snapshot.trackOrder.lazy.compactMap { snapshot.tracks[$0] }.filter { track in
			matches(track.title) || track.artists.contains { matches($0.name) } || matches(track.album?.title)
		}.prefix(limit))
		results.topHit = results.artists.first { $0.name.caseInsensitiveCompare(term) == .orderedSame }?.id
			?? results.albums.first?.id
			?? results.tracks.first?.id
		return results
	}

	// MARK: - Library

	func libraryArtists() async throws -> [MediaArtist] {
		try await currentSnapshot().artists.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
	}

	func libraryAlbums() async throws -> [MediaAlbum] {
		let snapshot = try await currentSnapshot()
		return snapshot.albumOrder.compactMap { snapshot.albums[$0] }
	}

	func libraryTracks() async throws -> [MediaTrack] {
		let snapshot = try await currentSnapshot()
		return snapshot.trackOrder.compactMap { snapshot.tracks[$0] }
	}

	func libraryVideos() async throws -> [MediaVideo] {
		[]
	}

	func libraryPlaylists() async throws -> [MediaPlaylist] {
		let snapshot = try await currentSnapshot()
		return snapshot.playlistOrder.compactMap { snapshot.playlists[$0] }
	}

	func isInLibrary(_ id: MediaID) async throws -> Bool {
		let snapshot = try await currentSnapshot()
		guard owns(id) else { return false }
		return switch id.kind {
		case .track: snapshot.tracks[id.value] != nil
		case .album: snapshot.albums[id.value] != nil
		case .artist: snapshot.artists[id.value] != nil
		case .playlist: snapshot.playlists[id.value] != nil
		case .video, .mix: false
		}
	}

	func addToLibrary(_ id: MediaID) async throws {
		throw StreamingServiceError.readOnly
	}

	func removeFromLibrary(_ id: MediaID) async throws {
		throw StreamingServiceError.readOnly
	}

	// MARK: - Playback

	/// The song's own file, in the quality it's stored in
	func playbackSource(for track: MediaID, quality: AudioQualityTier, preferSpatialAudio: Bool) async throws -> PlaybackSource {
		let snapshot = try await currentSnapshot()
		let value = try ownValue(of: track, kind: .track)
		guard let item = snapshot.tracks[value], let file = playableFile(for: value, in: snapshot) else {
			throw StreamingServiceError.notFound(track)
		}
		return PlaybackSource(
			url: file,
			pathExtension: file.pathExtension,
			isSpatialAudio: false,
			deliveredQuality: item.bestQuality,
			sampleRate: nil,
			bitDepth: nil,
			makeAsset: { AVURLAsset(url: file, options: $0) },
			download: { destination in
				if FileManager.default.fileExists(atPath: destination.path) {
					try FileManager.default.removeItem(at: destination)
				}
				try FileManager.default.copyItem(at: file, to: destination)
			}
		)
	}

	/// The song in the folder the user picked, else where the library says it is
	private func playableFile(for value: String, in snapshot: MusicLibrarySnapshot) -> URL? {
		guard let file = snapshot.files[value] else { return nil }
		let picked = mediaFolder.access().flatMap {
			MusicLibraryMediaFolder.location(of: file, in: $0, defaultFolder: snapshot.mediaFolder)
		}
		return [picked, file].compactMap(\.self).first { FileManager.default.isReadableFile(atPath: $0.path) }
	}

	// MARK: - Artwork

	/// Artwork is a song's ID, whose image the library hands out as data. It's written to the caches folder the first time it's asked for.
	func artworkURL(for artwork: MediaArtwork, size: Int) -> URL? {
		guard case let .providerToken(trackValue) = artwork else {
			return artwork.bestURL(for: size)
		}
		return reader.artworkFile(forTrack: trackValue)
	}
}

/// Owns the `ITLibrary`, which is read off the main thread, and writes artwork files from it
nonisolated private final class MusicLibraryReader: @unchecked Sendable {
	private let lock = NSLock()
	private var library: ITLibrary?
	private var items: [String: ITLibMediaItem] = [:]

	private static let artworkFolder = URL.cachesDirectory.appending(path: "MusicLibraryArtwork", directoryHint: .isDirectory)

	@concurrent
	func load() async throws -> MusicLibrarySnapshot {
		try lock.withLock {
			let library: ITLibrary
			if let existing = self.library {
				guard existing.reloadData() else {
					throw StreamingServiceError.requestFailed
				}
				library = existing
			} else {
				do {
					library = try ITLibrary(apiVersion: "1.1")
				} catch {
					logger.error("Couldn't open the Music library: \(error.localizedDescription, privacy: .public)")
					throw StreamingServiceError.invalidCredentials(description: "Tondal can't read the Music library. Allow access in System Settings › Privacy & Security › Media & Apple Music.")
				}
				self.library = library
			}
			items = Dictionary(
				library.allMediaItems.map { (MusicLibrarySnapshot.value($0.persistentID), $0) },
				uniquingKeysWith: { first, _ in first }
			)
			return MusicLibrarySnapshot(library: library)
		}
	}

	func artworkFile(forTrack value: String) -> URL? {
		let base = Self.artworkFolder.appending(path: value)
		for pathExtension in ["jpg", "png"] {
			let file = base.appendingPathExtension(pathExtension)
			if FileManager.default.fileExists(atPath: file.path) {
				return file
			}
		}
		let image: (data: Data, pathExtension: String)? = lock.withLock {
			guard let artwork = items[value]?.artwork else { return nil }
			switch artwork.imageDataFormat {
			case .JPEG:
				return artwork.imageData.map { ($0, "jpg") }
			case .PNG:
				return artwork.imageData.map { ($0, "png") }
			default:
				return artwork.image?.tiffRepresentation
					.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
					.map { ($0, "png") }
			}
		}
		guard let (data, pathExtension) = image else { return nil }
		let file = base.appendingPathExtension(pathExtension)
		do {
			try FileManager.default.createDirectory(at: Self.artworkFolder, withIntermediateDirectories: true)
			try data.write(to: file, options: .atomic)
			return file
		} catch {
			logger.error("Couldn't store artwork from the Music library: \(error.localizedDescription, privacy: .public)")
			return nil
		}
	}

	func discardArtwork() {
		try? FileManager.default.removeItem(at: Self.artworkFolder)
	}
}
#endif
