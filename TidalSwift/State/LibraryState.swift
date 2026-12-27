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

private let logger = Logger(category: "LibraryState")

/// The library, the gate into its copy in the offline database.
///
/// Its rows are the truth: loading from the account's service and editing write them, and each kind's observation sets the IDs,
/// which views and context menus check right away, and the lists of `ViewState`.
/// An edit writes its row first, then asks Tidal, one request after the other, and puts back the row there was if Tidal refuses.
@Observable
final class LibraryState {
	@ObservationIgnored private let service: any StreamingService
	@ObservationIgnored private let streaming: StreamingServiceRegistry
	/// Tidal's downloads, which a deleted playlist leaves. Nil for other providers.
	@ObservationIgnored private let offline: Offline?
	/// The column states of the account's windows, which get the lists the observations decode
	@ObservationIgnored var viewStates: () -> [ViewState] = { [] }
	
	/// By each kind's ``MediaID/value``
	private(set) var trackIds: Set<String> = []
	private(set) var albumIds: Set<String> = []
	private(set) var artistIds: Set<String> = []
	private(set) var videoIds: Set<String> = []
	private(set) var playlistIds: Set<String> = []
	/// Newest first, for the sidebar
	private(set) var playlists: [MediaPlaylist] = []
	
	@ObservationIgnored private(set) var tracks: [MediaTrack] = []
	@ObservationIgnored private(set) var albums: [MediaAlbum] = []
	@ObservationIgnored private(set) var artists: [MediaArtist] = []
	
	@ObservationIgnored private var database: OfflineDatabase?
	@ObservationIgnored private var setupTask: Task<Void, Never>?
	@ObservationIgnored private var observationTasks: [Task<Void, Never>] = []
	/// The last write. Each waits for the one before, so loads and edits reach the database in order.
	@ObservationIgnored private var lastWrite: Task<Void, Never>?
	
	@ObservationIgnored private var decodedTracks = DecodedItems<MediaTrack>()
	@ObservationIgnored private var decodedAlbums = DecodedItems<MediaAlbum>()
	@ObservationIgnored private var decodedArtists = DecodedItems<MediaArtist>()
	@ObservationIgnored private var decodedVideos = DecodedItems<MediaVideo>()
	@ObservationIgnored private var decodedPlaylists = DecodedItems<MediaPlaylist>()
	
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
	@ObservationIgnored private let accountID: StreamingAccount.ID
	
	/// - Parameter database: Opens the database the library is kept in
	init(service: any StreamingService, streaming: StreamingServiceRegistry, offline: Offline?, accountID: StreamingAccount.ID, database: @escaping () async -> OfflineDatabase?) {
		self.accountID = accountID
		self.service = service
		self.streaming = streaming
		self.offline = offline
		setupTask = Task { [weak self] in
			guard let database = await database() else {
				logger.error("The library database isn't there")
				return
			}
			guard let self else { return }
			self.database = database
			self.startObserving(database)
		}
	}
	
	/// Whether the item of any kind is in the library
	func contains(_ id: MediaID) -> Bool {
		guard id.provider == service.providerID else { return false }
		return switch id.kind {
		case .track: trackIds.contains(id.value)
		case .album: albumIds.contains(id.value)
		case .artist: artistIds.contains(id.value)
		case .video: videoIds.contains(id.value)
		case .playlist: playlistIds.contains(id.value)
		case .mix: false
		}
	}
	
	/// Whether the service lets the library be changed, which a read-only library like the Music app's doesn't
	var isEditable: Bool {
		service.supports(.libraryEditing)
	}
	
	// MARK: - Observing
	
	private func startObserving(_ database: OfflineDatabase) {
		for kind in LibraryKind.allCases {
			let observation = database.libraryObservation(of: kind)
			observationTasks.append(Task { [weak self] in
				do {
					for try await rows in observation.values(in: database.dbPool) {
						guard let self else { return }
						await self.rowsChanged(kind, rows)
					}
				} catch {
					logger.error("Observing the library's \(kind.rawValue, privacy: .public)s failed: \(error.localizedDescription)")
				}
			})
		}
	}
	
	/// Called for one change of a kind after the other, as decoding suspends
	private func rowsChanged(_ kind: LibraryKind, _ rows: [LibraryRow]) async {
		let ids = Set(rows.map(\.id))
		switch kind {
		case .track:
			decodedTracks = await decodedTracks.updated(for: rows)
			if ids != trackIds { trackIds = ids }
			let items = decodedTracks.items
			tracks = items
			viewStates().forEach { $0.libraryChanged(tracks: items) }
		case .album:
			decodedAlbums = await decodedAlbums.updated(for: rows)
			if ids != albumIds { albumIds = ids }
			let items = decodedAlbums.items
			albums = items
			viewStates().forEach { $0.libraryChanged(albums: items) }
			WidgetBridge.publish(albums: items, service: service, accountID: accountID)
		case .artist:
			decodedArtists = await decodedArtists.updated(for: rows)
			if ids != artistIds { artistIds = ids }
			let items = decodedArtists.items
			artists = items
			viewStates().forEach { $0.libraryChanged(artists: items) }
		case .video:
			decodedVideos = await decodedVideos.updated(for: rows)
			if ids != videoIds { videoIds = ids }
			let items = decodedVideos.items
			viewStates().forEach { $0.libraryChanged(videos: items) }
		case .playlist:
			decodedPlaylists = await decodedPlaylists.updated(for: rows)
			if ids != playlistIds { playlistIds = ids }
			let items = decodedPlaylists.items
			if items != playlists { playlists = items }
			viewStates().forEach { $0.libraryChanged(playlists: items) }
		}
	}
	
	// MARK: - Loading
	
	/// Loads the whole library, at most every 10 seconds unless forced. A kind that fails to load keeps what it had.
	func refresh(force: Bool = false) {
		if !force, let lastRefreshTime, ContinuousClock.now - lastRefreshTime < .seconds(10) {
			return
		}
		startLoading(syncing: false)
	}

	/// Has the service sync its library with its source first, then loads the whole library
	func sync() {
		startLoading(syncing: true)
	}

	private func startLoading(syncing: Bool) {
		lastRefreshTime = .now
		refreshTask?.cancel()
		refreshTask = Task {
			let work = { [self] in
				if syncing {
					do {
						try await service.syncLibrary()
					} catch {
						logger.error("Couldn't sync the library: \(error.localizedDescription, privacy: .public)")
					}
				}
				await loadAll()
			}
			if let viewState = viewStates().first {
				await viewState.loading(work)
			} else {
				await work()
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
	
	/// Loads one kind of library items from the service into the database, newest first
	/// - Returns: Whether they were loaded and stored
	@discardableResult
	func load(_ kind: LibraryKind) async -> Bool {
		let confirmedBefore = confirmationCount
		let rows: [LibraryRow]
		do {
			switch kind {
			case .track:
				rows = try await Self.rows(service.libraryTracks(), id: \.id, addedAt: \.dateAdded)
			case .album:
				rows = try await Self.rows(service.libraryAlbums(), id: \.id, addedAt: \.dateAdded)
			case .artist:
				rows = try await Self.rows(service.libraryArtists(), id: \.id, addedAt: \.dateAdded)
			case .video:
				rows = try await service.supports(.videos) ? Self.rows(service.libraryVideos(), id: \.id, addedAt: \.dateAdded) : []
			case .playlist:
				rows = try await Self.rows(service.libraryPlaylists(), id: \.id, addedAt: \.dateAdded)
			}
		} catch {
			logger.error("Couldn't load the library's \(kind.rawValue, privacy: .public)s: \(error.localizedDescription, privacy: .public)")
			return false
		}
		return await store(kind, rows: rows, confirmedBefore: confirmedBefore)
	}
	
	/// Items without a date keep the service's order, newest first
	@concurrent
	private nonisolated static func rows<Item: Encodable & Sendable>(_ items: [Item], id: @Sendable (Item) -> MediaID, addedAt: @Sendable (Item) -> Date?) async -> [LibraryRow] {
		items.enumerated().map { index, item in
			row(id: id(item).value, addedAt: addedAt(item) ?? Date(timeIntervalSince1970: TimeInterval(items.count - index)), item: item)
		}
	}
	
	/// Stores the library's playlists the folders were loaded with, so they don't have to be loaded again
	/// - Parameter confirmedBefore: `confirmationCount` from before the folders were requested
	func store(playlistsIn items: [LibraryPlaylistItem], confirmedBefore: Int) async {
		let rows = await Self.rows(playlistsIn: items)
		await store(.playlist, rows: rows, confirmedBefore: confirmedBefore)
	}
	
	@concurrent
	private nonisolated static func rows(playlistsIn items: [LibraryPlaylistItem]) async -> [LibraryRow] {
		items.compactMap { item in
			guard case let .playlist(playlist, _, addedAt) = item else { return nil }
			return row(id: playlist.id.value, addedAt: addedAt ?? .distantPast, item: playlist)
		}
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
	
	func add(track: MediaTrack) {
		edit(.track, of: track.id, to: Self.row(id: track.id.value, addedAt: .now, item: track), request: { try await $0.addToLibrary($1) })
	}
	
	func remove(track: MediaTrack) {
		edit(.track, of: track.id, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	/// - Parameter isPartial: For an album as a track has it, which lacks the artists, so it isn't listed until the next load
	func add(album: MediaAlbum, isPartial: Bool = false) {
		edit(
			.album,
			of: album.id,
			to: Self.row(id: album.id.value, addedAt: .now, item: isPartial ? nil : album),
			request: { try await $0.addToLibrary($1) }
		)
	}
	
	func remove(album: MediaAlbum) {
		edit(.album, of: album.id, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	func add(artist: MediaArtist) {
		edit(.artist, of: artist.id, to: Self.row(id: artist.id.value, addedAt: .now, item: artist), request: { try await $0.addToLibrary($1) })
	}
	
	func remove(artist: MediaArtist) {
		edit(.artist, of: artist.id, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	func add(video: MediaVideo) {
		edit(.video, of: video.id, to: Self.row(id: video.id.value, addedAt: .now, item: video), request: { try await $0.addToLibrary($1) })
	}
	
	func remove(video: MediaVideo) {
		edit(.video, of: video.id, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	func add(playlist: MediaPlaylist) {
		edit(.playlist, of: playlist.id, to: Self.row(id: playlist.id.value, addedAt: .now, item: playlist), request: { try await $0.addToLibrary($1) })
	}
	
	func remove(playlist: MediaPlaylist) {
		edit(.playlist, of: playlist.id, to: nil, request: { try await $0.removeFromLibrary($1) })
	}
	
	/// Deletes an own playlist. It leaves the library right away, and its offline copy once the service deleted it.
	func delete(playlist: MediaPlaylist) {
		let offline = offline
		edit(
			.playlist,
			of: playlist.id,
			to: nil,
			request: { try await $0.deletePlaylist($1) },
			completion: { accepted, _ in
				if accepted {
					await offline?.remove(playlist: playlist.id)
				}
			}
		)
	}
	
	/// A new own playlist is in the library at once. Tidal created it already, so there's nothing to ask or undo.
	/// - Parameter folderId: The folder it was created in, nil for the root
	func playlistCreated(_ playlist: MediaPlaylist, in folderId: String? = nil) {
		viewStates().forEach { $0.playlistCreated(playlist, in: folderId) }
		let row = Self.row(id: playlist.id.value, addedAt: .now, item: playlist)
		write { database in
			try await database.setLibrary(.playlist, id: row.id, to: row)
		}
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
					logger.error("The service refused to \(row == nil ? "remove" : "add", privacy: .public) library \(kind.rawValue, privacy: .public) \(id, privacy: .public), putting back what was there")
					edits[key] = nil
					if let previousRow {
						write { database in
							try await database.setLibrary(kind, id: id, to: previousRow)
						}
					}
				}
			} else if !accepted {
				logger.error("The service refused an earlier edit of library \(kind.rawValue, privacy: .public) \(id, privacy: .public), a later one stays")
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
	
	private nonisolated static func row<Item: Encodable>(id: String, addedAt: Date, item: Item?) -> LibraryRow {
		LibraryRow(id: id, addedAt: addedAt, payload: item.flatMap { try? JSONEncoder().encode($0) })
	}
}

/// The items of the observed rows, decoding only the ones that are new or changed
private nonisolated struct DecodedItems<Item: Decodable & Sendable>: Sendable {
	private var decoded: [String: (payload: Data, item: Item)] = [:]
	/// In the order of the rows, without the ones that have no item
	private(set) var items: [Item] = []
	
	@concurrent
	func updated(for rows: [LibraryRow]) async -> Self {
		let decoder = JSONDecoder()
		var next = Self()
		next.items.reserveCapacity(rows.count)
		for row in rows {
			guard let payload = row.payload else { continue }
			if let known = decoded[row.id], known.payload == payload {
				next.decoded[row.id] = known
				next.items.append(known.item)
			} else if let item = try? decoder.decode(Item.self, from: payload) {
				next.decoded[row.id] = (payload, item)
				next.items.append(item)
			}
		}
		return next
	}
}
