//
//  LibraryState.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 13.11.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import Foundation
import GRDB
import OSLog
import TidalSwiftLib

private let logger = Logger(category: "LibraryState")

/// The library, the gate into its copy in the offline database.
///
/// Its rows are the truth: loading from Tidal and editing write them, and each kind's observation sets the IDs,
/// which views and context menus check right away, and the lists of `ViewState`.
/// An edit writes its row first, then asks Tidal, one request after the other, and puts back the row there was if Tidal refuses.
@Observable
final class LibraryState {
	@ObservationIgnored private let session: Session
	@ObservationIgnored private let streaming: StreamingServiceRegistry
	@ObservationIgnored private let offline: Offline
	/// Gets the lists the observations decode
	@ObservationIgnored weak var viewState: ViewState?
	
	private(set) var trackIds: Set<Int> = []
	private(set) var albumIds: Set<Int> = []
	private(set) var artistIds: Set<Int> = []
	private(set) var videoIds: Set<Int> = []
	private(set) var playlistIds: Set<String> = []
	/// Newest first, for the sidebar
	private(set) var playlists: [Playlist] = []
	
	@ObservationIgnored private(set) var tracks: [Track] = []
	@ObservationIgnored private(set) var albums: [Album] = []
	@ObservationIgnored private(set) var artists: [Artist] = []
	
	@ObservationIgnored private var database: OfflineDatabase?
	@ObservationIgnored private var setupTask: Task<Void, Never>?
	@ObservationIgnored private var observationTasks: [Task<Void, Never>] = []
	/// The last write. Each waits for the one before, so loads and edits reach the database in order.
	@ObservationIgnored private var lastWrite: Task<Void, Never>?
	
	@ObservationIgnored private var decodedTracks = DecodedItems<Track>()
	@ObservationIgnored private var decodedAlbums = DecodedItems<Album>()
	@ObservationIgnored private var decodedArtists = DecodedItems<Artist>()
	@ObservationIgnored private var decodedVideos = DecodedItems<Video>()
	@ObservationIgnored private var decodedPlaylists = DecodedItems<Playlist>()
	
	@ObservationIgnored private var refreshTask: Task<Void, Never>?
	@ObservationIgnored private var lastRefreshTime: ContinuousClock.Instant?
	
	private struct EditKey: Hashable {
		let kind: LibraryKind
		let id: String
	}
	
	private struct Edit {
		let number: Int
		/// Nil for a removal
		let row: LibraryRow?
		/// Counts the confirmations, so a load can tell whether it started after this one
		var confirmation: Int?
	}
	
	/// The latest edit of each item, until a load started after Tidal confirmed it.
	/// A load writes them again, as it may have gotten the library before Tidal had them.
	@ObservationIgnored private var edits: [EditKey: Edit] = [:]
	@ObservationIgnored private var editCount = 0
	@ObservationIgnored private var confirmationCount = 0
	/// The last request to Tidal. Each waits for the one before, so Tidal gets them in order.
	@ObservationIgnored private var lastRequest: Task<Void, Never>?
	
	init(session: Session, streaming: StreamingServiceRegistry, offline: Offline) {
		self.session = session
		self.streaming = streaming
		self.offline = offline
		// The local library is in the offline database
		setupTask = Task { [weak self, offline] in
			guard let database = await offline.libraryDatabase() else {
				logger.error("The library database isn't there")
				return
			}
			guard let self else { return }
			self.database = database
			self.startObserving(database)
		}
	}
	
	func contains(track: Track) -> Bool {
		trackIds.contains(track.id)
	}
	
	func contains(album: Album) -> Bool {
		albumIds.contains(album.id)
	}
	
	func contains(artist: Artist) -> Bool {
		artistIds.contains(artist.id)
	}
	
	func contains(video: Video) -> Bool {
		videoIds.contains(video.id)
	}
	
	func contains(playlist: Playlist) -> Bool {
		playlistIds.contains(playlist.uuid)
	}
	
	// MARK: - Observing
	
	private func startObserving(_ database: OfflineDatabase) {
		for kind in LibraryKind.allCases {
			let observation = database.libraryObservation(of: kind)
			observationTasks.append(Task { [weak self] in
				do {
					for try await rows in observation.values(in: database.dbPool) {
						guard let self else { return }
						self.rowsChanged(kind, rows)
					}
				} catch {
					logger.error("Observing the library's \(kind.rawValue, privacy: .public)s failed: \(error.localizedDescription)")
				}
			})
		}
	}
	
	private func rowsChanged(_ kind: LibraryKind, _ rows: [LibraryRow]) {
		switch kind {
		case .track:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != trackIds { trackIds = ids }
			let items = decodedTracks.items(for: rows)
			tracks = items
			viewState?.libraryChanged(tracks: items)
		case .album:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != albumIds { albumIds = ids }
			let items = decodedAlbums.items(for: rows)
			albums = items
			viewState?.libraryChanged(albums: items)
			WidgetBridge.publish(albums: items, session: session)
		case .artist:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != artistIds { artistIds = ids }
			let items = decodedArtists.items(for: rows)
			artists = items
			viewState?.libraryChanged(artists: items)
		case .video:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != videoIds { videoIds = ids }
			viewState?.libraryChanged(videos: decodedVideos.items(for: rows))
		case .playlist:
			let ids = Set(rows.map(\.id))
			if ids != playlistIds { playlistIds = ids }
			let items = decodedPlaylists.items(for: rows)
			if items != playlists { playlists = items }
			viewState?.libraryChanged(playlists: items)
		}
	}
	
	// MARK: - Loading
	
	/// Loads the whole library, at most every 10 seconds unless forced. A kind that fails to load keeps what it had.
	func refresh(force: Bool = false) {
		if !force, let lastRefreshTime, ContinuousClock.now - lastRefreshTime < .seconds(10) {
			return
		}
		lastRefreshTime = .now
		refreshTask?.cancel()
		refreshTask = Task {
			if let viewState {
				await viewState.loading(loadAll)
			} else {
				await loadAll()
			}
			logger.debug("Loaded \(self.trackIds.count) tracks, \(self.albumIds.count) albums, \(self.artistIds.count) artists, \(self.videoIds.count) videos and \(self.playlistIds.count) playlists")
		}
	}
	
	private func loadAll() async {
		for kind in [LibraryKind.playlist, .album, .artist, .video, .track] {
			guard !Task.isCancelled else { return }
			await load(kind)
		}
	}
	
	/// Loads one kind of library items from Tidal into the database, newest first
	/// - Returns: Whether they were loaded and stored
	@discardableResult
	func load(_ kind: LibraryKind) async -> Bool {
		guard let favorites = session.favorites else { return false }
		let confirmedBefore = confirmationCount
		let rows: [LibraryRow]
		switch kind {
		case .track:
			guard let items = await favorites.tracks(order: .dateAdded, orderDirection: .descending) else { return false }
			rows = items.map { Self.row(id: String($0.item.id), addedAt: $0.created, item: $0.item) }
		case .album:
			guard let items = await favorites.albums(order: .dateAdded, orderDirection: .descending) else { return false }
			rows = items.map { Self.row(id: String($0.item.id), addedAt: $0.created, item: $0.item) }
		case .artist:
			guard let items = await favorites.artists(order: .dateAdded, orderDirection: .descending) else { return false }
			rows = items.map { Self.row(id: String($0.item.id), addedAt: $0.created, item: $0.item) }
		case .video:
			guard let items = await favorites.videos(order: .dateAdded, orderDirection: .descending) else { return false }
			rows = items.map { Self.row(id: String($0.item.id), addedAt: $0.created, item: $0.item) }
		case .playlist:
			guard let items = await favorites.playlists(order: .dateAdded, orderDirection: .descending) else { return false }
			rows = items.map { Self.row(id: $0.playlist.uuid, addedAt: $0.created, item: $0.playlist) }
		}
		return await store(kind, rows: rows, confirmedBefore: confirmedBefore)
	}
	
	/// Stores the library's playlists the folders were loaded with, so they don't have to be loaded again
	/// - Parameter confirmedBefore: `confirmationCount` from before the folders were requested
	func store(playlistsIn items: [PlaylistFolderItem], confirmedBefore: Int) async {
		let rows = items.compactMap { item -> LibraryRow? in
			guard case let .playlist(playlist, _, addedAt) = item else { return nil }
			return Self.row(id: playlist.uuid, addedAt: addedAt ?? .distantPast, item: playlist)
		}
		await store(.playlist, rows: rows, confirmedBefore: confirmedBefore)
	}
	
	/// For `store(playlistsIn:confirmedBefore:)`, taken before loading
	var currentConfirmation: Int {
		confirmationCount
	}
	
	@discardableResult
	private func store(_ kind: LibraryKind, rows: [LibraryRow], confirmedBefore: Int) async -> Bool {
		let stored = await write { [self] database in
			try await database.replaceLibrary(kind, with: rows, applying: editedRows(of: kind))
		}.value != nil
		if stored {
			// Tidal had these edits before the library was loaded
			edits = edits.filter { key, edit in
				key.kind != kind || edit.confirmation.map { $0 > confirmedBefore } ?? true
			}
		}
		return stored
	}
	
	/// After logging out
	func clear() {
		refreshTask?.cancel()
		edits = [:]
		lastRefreshTime = nil
		write { database in
			try await database.clearLibrary()
		}
	}
	
	// MARK: - Editing
	
	func add(track: Track) {
		setInLibrary(true, track: track)
	}
	
	func remove(track: Track) {
		setInLibrary(false, track: track)
	}
	
	/// - Parameter isPartial: For an album as a track has it, which lacks the artists, so it isn't listed until the next load
	func add(album: Album, isPartial: Bool = false) {
		edit(
			.album,
			of: album.streamingID,
			to: Self.row(id: String(album.id), addedAt: .now, item: isPartial ? nil : album),
			request: { try await $0.addToLibrary($1) }
		)
	}
	
	func remove(album: Album) {
		edit(.album, of: album.streamingID, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	func add(artist: Artist) {
		edit(
			.artist,
			of: artist.streamingID,
			to: Self.row(id: String(artist.id), addedAt: .now, item: artist),
			request: { try await $0.addToLibrary($1) }
		)
	}
	
	func remove(artist: Artist) {
		edit(.artist, of: artist.streamingID, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	func add(video: Video) {
		edit(
			.video,
			of: video.streamingID,
			to: Self.row(id: String(video.id), addedAt: .now, item: video),
			request: { try await $0.addToLibrary($1) }
		)
	}
	
	func remove(video: Video) {
		edit(.video, of: video.streamingID, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	func add(playlist: Playlist) {
		edit(
			.playlist,
			of: playlist.streamingID,
			to: Self.row(id: playlist.uuid, addedAt: .now, item: playlist),
			request: { try await $0.addToLibrary($1) }
		)
	}
	
	func remove(playlist: Playlist) {
		edit(.playlist, of: playlist.streamingID, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	/// Deletes an own playlist. It leaves the library right away, and its offline copy once Tidal deleted it.
	func delete(playlist: Playlist) {
		let offline = offline
		edit(
			.playlist,
			of: playlist.streamingID,
			to: nil,
			request: { try await $0.deletePlaylist($1) },
			completion: { accepted, _ in
				if accepted {
					await offline.remove(playlist: playlist)
				}
			}
		)
	}
	
	/// A new own playlist is in the library at once. Tidal created it already, so there's nothing to ask or undo.
	/// - Parameter folderId: The folder it was created in, nil for the root
	func playlistCreated(_ playlist: Playlist, in folderId: String? = nil) {
		viewState?.playlistCreated(playlist, in: folderId)
		let row = Self.row(id: playlist.uuid, addedAt: .now, item: playlist)
		write { database in
			try await database.setLibrary(.playlist, id: row.id, to: row)
		}
	}
	
	private func setInLibrary(_ isInLibrary: Bool, track: Track) {
		edit(
			.track,
			of: track.streamingID,
			to: isInLibrary ? Self.row(id: String(track.id), addedAt: .now, item: track) : nil,
			request: { isInLibrary ? try await $0.addToLibrary($1) : try await $0.removeFromLibrary($1) }
		)
	}
	
	/// Writes an edit's row right away, then asks the service that owns the item. Puts back the row there was if it refuses and no later edit of the item came since.
	/// - Parameters:
	///   - row: Nil for a removal
	///   - request: Throws if the service refuses
	///   - completion: Gets whether the service accepted, and whether this is still the latest edit of the item
	private func edit(
		_ kind: LibraryKind,
		of mediaID: MediaID,
		to row: LibraryRow?,
		request: @escaping (any StreamingService, MediaID) async throws -> Void,
		completion: @escaping (_ accepted: Bool, _ isLatest: Bool) async -> Void = { _, _ in }
	) {
		let id = mediaID.value
		let key = EditKey(kind: kind, id: id)
		editCount += 1
		let number = editCount
		edits[key] = Edit(number: number, row: row)
		let written = write { database in
			try await database.setLibrary(kind, id: id, to: row)
		}
		
		let previousRequest = lastRequest
		lastRequest = Task {
			// Nil if the row couldn't be written, then there's nothing to put back
			let previousRow = await written.value
			await previousRequest?.value
			let accepted = if let service = streaming.service(owning: mediaID) { (try? await request(service, mediaID)) != nil } else { false }
			let isLatest = edits[key]?.number == number
			if isLatest {
				if accepted {
					confirmationCount += 1
					edits[key]?.confirmation = confirmationCount
				} else {
					logger.error("Tidal refused to \(row == nil ? "remove" : "add", privacy: .public) library \(kind.rawValue, privacy: .public) \(id, privacy: .public), putting back what was there")
					edits[key] = nil
					if let previousRow {
						write { database in
							try await database.setLibrary(kind, id: id, to: previousRow)
						}
					}
				}
			} else if !accepted {
				logger.error("Tidal refused an earlier edit of library \(kind.rawValue, privacy: .public) \(id, privacy: .public), a later one stays")
			}
			await completion(accepted, isLatest)
		}
	}
	
	/// The rows of the edits of a kind a load has to keep, by ID, nil for a removal
	private func editedRows(of kind: LibraryKind) -> [String: LibraryRow?] {
		var rows: [String: LibraryRow?] = [:]
		for (key, edit) in edits where key.kind == kind {
			rows.updateValue(edit.row, forKey: key.id)
		}
		return rows
	}
	
	// MARK: - Database
	
	/// Runs after the writes before, once the database is open
	/// - Returns: The result, nil if the database isn't there or the write failed
	@discardableResult
	private func write<Result: Sendable>(_ operation: @escaping (OfflineDatabase) async throws -> Result) -> Task<Result?, Never> {
		let previous = lastWrite
		let task = Task { () -> Result? in
			await previous?.value
			await setupTask?.value
			guard let database else { return nil }
			do {
				return try await operation(database)
			} catch {
				logger.error("Writing the library failed: \(error.localizedDescription)")
				return nil
			}
		}
		lastWrite = Task {
			_ = await task.value
		}
		return task
	}
	
	private static func row<Item: Encodable>(id: String, addedAt: Date, item: Item?) -> LibraryRow {
		LibraryRow(id: id, addedAt: addedAt, payload: item.flatMap { try? JSONEncoder().encode($0) })
	}
}

/// The items of the observed rows, decoding only the ones that are new or changed
private struct DecodedItems<Item: Decodable> {
	private var decoded: [String: (payload: Data, item: Item)] = [:]
	
	/// Skips the rows without an item
	mutating func items(for rows: [LibraryRow]) -> [Item] {
		let decoder = JSONDecoder()
		var next: [String: (payload: Data, item: Item)] = [:]
		var items: [Item] = []
		for row in rows {
			guard let payload = row.payload else { continue }
			if let known = decoded[row.id], known.payload == payload {
				next[row.id] = known
				items.append(known.item)
			} else if let item = try? decoder.decode(Item.self, from: payload) {
				next[row.id] = (payload, item)
				items.append(item)
			}
		}
		decoded = next
		return items
	}
}
