//
//  FavoritesState.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 13.11.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import Foundation
import GRDB
import OSLog
import TidalSwiftLib

private let logger = Logger(category: "FavoritesState")

/// The favorites, the gate into the local library in the offline database.
///
/// Its rows are the truth: loading from Tidal and editing write them, and each kind's observation sets the IDs,
/// which views and context menus check right away, and the lists of `ViewState`.
/// An edit writes its row first, then asks Tidal, one request after the other, and puts back the row there was if Tidal refuses.
@Observable
final class FavoritesState {
	@ObservationIgnored private let session: Session
	@ObservationIgnored private let offline: Offline
	/// Gets the lists the observations decode
	@ObservationIgnored weak var viewState: ViewState?
	
	private(set) var trackIds: Set<Int> = []
	private(set) var albumIds: Set<Int> = []
	private(set) var artistIds: Set<Int> = []
	private(set) var videoIds: Set<Int> = []
	private(set) var playlistIds: Set<String> = []
	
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
		let kind: FavoriteKind
		let id: String
	}
	
	private struct Edit {
		let number: Int
		/// Nil for a removal
		let row: FavoriteRow?
		/// Counts the confirmations, so a load can tell whether it started after this one
		var confirmation: Int?
	}
	
	/// The latest edit of each item, until a load started after Tidal confirmed it.
	/// A load writes them again, as it may have gotten the favorites before Tidal had them.
	@ObservationIgnored private var edits: [EditKey: Edit] = [:]
	@ObservationIgnored private var editCount = 0
	@ObservationIgnored private var confirmationCount = 0
	/// The last request to Tidal. Each waits for the one before, so Tidal gets them in order.
	@ObservationIgnored private var lastRequest: Task<Void, Never>?
	
	init(session: Session, offline: Offline) {
		self.session = session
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
		for kind in FavoriteKind.allCases {
			let observation = database.libraryObservation(of: kind)
			observationTasks.append(Task { [weak self] in
				do {
					for try await rows in observation.values(in: database.dbPool) {
						guard let self else { return }
						self.rowsChanged(kind, rows)
					}
				} catch {
					logger.error("Observing the favorite \(kind.rawValue, privacy: .public)s failed: \(error.localizedDescription)")
				}
			})
		}
	}
	
	private func rowsChanged(_ kind: FavoriteKind, _ rows: [FavoriteRow]) {
		switch kind {
		case .track:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != trackIds { trackIds = ids }
			viewState?.favoritesChanged(tracks: decodedTracks.items(for: rows))
		case .album:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != albumIds { albumIds = ids }
			viewState?.favoritesChanged(albums: decodedAlbums.items(for: rows))
		case .artist:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != artistIds { artistIds = ids }
			viewState?.favoritesChanged(artists: decodedArtists.items(for: rows))
		case .video:
			let ids = Set(rows.compactMap { Int($0.id) })
			if ids != videoIds { videoIds = ids }
			viewState?.favoritesChanged(videos: decodedVideos.items(for: rows))
		case .playlist:
			let ids = Set(rows.map(\.id))
			if ids != playlistIds { playlistIds = ids }
			viewState?.favoritesChanged(playlists: decodedPlaylists.items(for: rows))
		}
	}
	
	// MARK: - Loading
	
	/// Loads all favorites, at most every 10 seconds unless forced. A kind that fails to load keeps what it had.
	func refresh(force: Bool = false) {
		if !force, let lastRefreshTime, ContinuousClock.now - lastRefreshTime < .seconds(10) {
			return
		}
		lastRefreshTime = .now
		refreshTask?.cancel()
		refreshTask = Task {
			for kind in [FavoriteKind.playlist, .album, .artist, .video, .track] {
				guard !Task.isCancelled else { return }
				await load(kind)
			}
			logger.debug("Loaded \(self.trackIds.count) tracks, \(self.albumIds.count) albums, \(self.artistIds.count) artists, \(self.videoIds.count) videos and \(self.playlistIds.count) playlists")
		}
	}
	
	/// Loads one kind of favorites from Tidal into the database, newest first
	/// - Returns: Whether they were loaded and stored
	@discardableResult
	func load(_ kind: FavoriteKind) async -> Bool {
		guard let favorites = session.favorites else { return false }
		let confirmedBefore = confirmationCount
		let rows: [FavoriteRow]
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
		let stored = await store(kind, rows: rows, confirmedBefore: confirmedBefore)
		if stored && kind == .track {
			offline.favoriteTracksConfirmed()
		}
		return stored
	}
	
	/// Stores the favorite playlists the folders were loaded with, so they don't have to be loaded again
	/// - Parameter confirmedBefore: `confirmationCount` from before the folders were requested
	func store(playlistsIn items: [PlaylistFolderItem], confirmedBefore: Int) async {
		let rows = items.compactMap { item -> FavoriteRow? in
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
	private func store(_ kind: FavoriteKind, rows: [FavoriteRow], confirmedBefore: Int) async -> Bool {
		let stored = await write { [self] database in
			try await database.replaceLibrary(kind, with: rows, applying: editedRows(of: kind))
		}.value != nil
		if stored {
			// Tidal had these edits before the favorites were loaded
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
		setFavorite(true, track: track)
	}
	
	func remove(track: Track) {
		setFavorite(false, track: track)
	}
	
	/// - Parameter isPartial: For an album as a track has it, which lacks the artists, so it isn't listed until the next load
	func add(album: Album, isPartial: Bool = false) {
		let albumId = album.id
		edit(
			.album,
			id: String(albumId),
			to: Self.row(id: String(albumId), addedAt: .now, item: isPartial ? nil : album),
			request: { await $0.addAlbum(albumId: albumId) }
		)
	}
	
	func remove(album: Album) {
		let albumId = album.id
		edit(.album, id: String(albumId), to: nil, request: { await $0.removeAlbum(albumId: albumId) })
	}
	
	func add(artist: Artist) {
		let artistId = artist.id
		edit(
			.artist,
			id: String(artistId),
			to: Self.row(id: String(artistId), addedAt: .now, item: artist),
			request: { await $0.addArtist(artistId: artistId) }
		)
	}
	
	func remove(artist: Artist) {
		let artistId = artist.id
		edit(.artist, id: String(artistId), to: nil, request: { await $0.removeArtist(artistId: artistId) })
	}
	
	func add(video: Video) {
		let videoId = video.id
		edit(
			.video,
			id: String(videoId),
			to: Self.row(id: String(videoId), addedAt: .now, item: video),
			request: { await $0.addVideo(videoId: videoId) }
		)
	}
	
	func remove(video: Video) {
		let videoId = video.id
		edit(.video, id: String(videoId), to: nil, request: { await $0.removeVideo(videoId: videoId) })
	}
	
	func add(playlist: Playlist) {
		let playlistId = playlist.uuid
		edit(
			.playlist,
			id: playlistId,
			to: Self.row(id: playlistId, addedAt: .now, item: playlist),
			request: { await $0.addPlaylist(playlistId: playlistId) }
		)
	}
	
	func remove(playlist: Playlist) {
		let playlistId = playlist.uuid
		edit(.playlist, id: playlistId, to: nil, request: { await $0.removePlaylist(playlistId: playlistId) })
	}
	
	/// Deletes an own playlist. It leaves the favorites right away, and its offline copy once Tidal deleted it.
	func delete(playlist: Playlist) {
		let session = session
		let offline = offline
		edit(
			.playlist,
			id: playlist.uuid,
			to: nil,
			request: { _ in await playlist.delete(session: session) },
			completion: { accepted, _ in
				if accepted {
					await offline.remove(playlist: playlist)
				}
			}
		)
	}
	
	/// A new own playlist is a favorite at once. Tidal created it already, so there's nothing to ask or undo.
	/// - Parameter folderId: The folder it was created in, nil for the root
	func playlistCreated(_ playlist: Playlist, in folderId: String? = nil) {
		viewState?.playlistCreated(playlist, in: folderId)
		let row = Self.row(id: playlist.uuid, addedAt: .now, item: playlist)
		write { database in
			try await database.setLibrary(.playlist, id: row.id, to: row)
		}
	}
	
	/// The library's favorite tracks are also the ones downloaded while they're saved offline
	private func setFavorite(_ isFavorite: Bool, track: Track) {
		let trackId = track.id
		let offline = offline
		edit(
			.track,
			id: String(trackId),
			to: isFavorite ? Self.row(id: String(trackId), addedAt: .now, item: track) : nil,
			request: { isFavorite ? await $0.addTrack(trackId: trackId) : await $0.removeTrack(trackId: trackId) },
			completion: { accepted, _ in
				if accepted {
					offline.favoriteTracksConfirmed()
				}
			}
		)
	}
	
	/// Writes an edit's row right away, then asks Tidal. Puts back the row there was if Tidal refuses and no later edit of the item came since.
	/// - Parameters:
	///   - row: Nil for a removal
	///   - completion: Gets whether Tidal accepted, and whether this is still the latest edit of the item
	private func edit(
		_ kind: FavoriteKind,
		id: String,
		to row: FavoriteRow?,
		request: @escaping (Favorites) async -> Bool,
		completion: @escaping (_ accepted: Bool, _ isLatest: Bool) async -> Void = { _, _ in }
	) {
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
			let accepted = if let favorites = session.favorites { await request(favorites) } else { false }
			let isLatest = edits[key]?.number == number
			if isLatest {
				if accepted {
					confirmationCount += 1
					edits[key]?.confirmation = confirmationCount
				} else {
					logger.error("Tidal refused to \(row == nil ? "remove" : "add", privacy: .public) favorite \(kind.rawValue, privacy: .public) \(id, privacy: .public), putting back what was there")
					edits[key] = nil
					if let previousRow {
						write { database in
							try await database.setLibrary(kind, id: id, to: previousRow)
						}
					}
				}
			} else if !accepted {
				logger.error("Tidal refused an earlier edit of favorite \(kind.rawValue, privacy: .public) \(id, privacy: .public), a later one stays")
			}
			await completion(accepted, isLatest)
		}
	}
	
	/// The rows of the edits of a kind a load has to keep, by ID, nil for a removal
	private func editedRows(of kind: FavoriteKind) -> [String: FavoriteRow?] {
		var rows: [String: FavoriteRow?] = [:]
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
				logger.error("Writing the favorites failed: \(error.localizedDescription)")
				return nil
			}
		}
		lastWrite = Task {
			_ = await task.value
		}
		return task
	}
	
	private static func row<Item: Encodable>(id: String, addedAt: Date, item: Item?) -> FavoriteRow {
		FavoriteRow(id: id, addedAt: addedAt, payload: item.flatMap { try? JSONEncoder().encode($0) })
	}
}

/// The items of the observed rows, decoding only the ones that are new or changed
private struct DecodedItems<Item: Decodable> {
	private var decoded: [String: (payload: Data, item: Item)] = [:]
	
	/// Skips the rows without an item
	mutating func items(for rows: [FavoriteRow]) -> [Item] {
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
