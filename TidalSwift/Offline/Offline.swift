//
//  Offline.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 12.12.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import Foundation
import GRDB
import OSLog
import SwiftUI
import TidalSwiftLib

nonisolated private let logger = Logger(category: "Offline")

/// Thin `@MainActor` `@Observable` facade over `OfflineDatabase` (GRDB) and `OfflineSyncEngine`.
/// Views observe `snapshot` IDs synchronously in O(1), while all SQLite writes,
/// file I/O, and network downloads run off the main thread.
@Observable
public final class Offline {
	@ObservationIgnored private unowned let session: Session
	@ObservationIgnored private let storage: AccountStorage
	/// Where the account's downloads go unless the user picks another folder
	@ObservationIgnored let defaultFolder: DownloadFolder
	@ObservationIgnored private var database: OfflineDatabase?
	@ObservationIgnored private var syncEngine: OfflineSyncEngine?
	@ObservationIgnored private var setupTask: Task<Void, Never>?
	@ObservationIgnored private var observationTask: Task<Void, Never>?
	
	@ObservationIgnored @AppStorage("offlinePreferDolbyAtmos") public private(set) var preferDolbyAtmos = false
	@ObservationIgnored @AppStorage("offlineAudioQuality") public private(set) var audioQuality = AudioQuality.high
	
	/// Where downloads go, ~/Music/Tidal unless the user picked another folder
	public private(set) var folderURL: URL
	public private(set) var isMovingFolder = false
	/// A folder the user picked is only reachable through its security scope, which stays open while it's in use
	@ObservationIgnored private var accessedFolderURL: URL?
	@ObservationIgnored private var folderBookmark: Data? {
		get { UserDefaults.standard.data(forKey: storage.defaultsKey("DownloadFolderBookmark")) }
		set { UserDefaults.standard.set(newValue, forKey: storage.defaultsKey("DownloadFolderBookmark")) }
	}
	
	/// Whether the offline library is being synced: its media or playlists
	public private(set) var isSyncing = false
	@ObservationIgnored private var lastSyncingReport = 0
	
	private var snapshot: OfflineSnapshot = .empty
	
	init(session: Session, downloadStatus: DownloadStatus, storage: AccountStorage) {
		self.session = session
		self.storage = storage
		self.defaultFolder = storage.defaultDownloadFolder
		let (folder, accessedFolderURL) = Self.resolveFolder(storage: storage)
		self.folderURL = folder.url
		self.accessedFolderURL = accessedFolderURL
		
		// Older versions stored the audio quality in the library's config
		if UserDefaults.standard.string(forKey: "offlineAudioQuality") == nil,
		   let configInformation = UserDefaults.standard.dictionary(forKey: "Config Information") as? [String: String],
		   let audioQualityString = configInformation["offlineAudioQuality"],
		   let audioQuality = AudioQuality(rawValue: audioQualityString) {
			self.audioQuality = audioQuality
		}
		
		let initialAudioQuality = AudioQuality(rawValue: UserDefaults.standard.string(forKey: "offlineAudioQuality") ?? "") ?? .high
		let initialPreferDolbyAtmos = UserDefaults.standard.bool(forKey: "offlinePreferDolbyAtmos")
		// Saving all favorite tracks offline is gone, with its files, see the database's v4 migration
		UserDefaults.standard.removeObject(forKey: "SaveFavoritesOffline")
		
		setupTask = Task { [weak self] in
			do {
				let database = try await OfflineDatabase.open(at: storage.offlineDatabaseURL)
				guard let self else { return }
				let syncEngine = OfflineSyncEngine(
					session: session,
					database: database,
					folder: folder,
					downloadStatus: downloadStatus,
					audioQuality: initialAudioQuality,
					preferDolbyAtmos: initialPreferDolbyAtmos,
					takesOverLegacyFolder: storage.isLegacy,
					onSyncingChange: { [weak self] number, isSyncing in
						// An older report can arrive after a newer one
						guard let self, number > self.lastSyncingReport else { return }
						self.lastSyncingReport = number
						self.isSyncing = isSyncing
					}
				)
				self.database = database
				self.syncEngine = syncEngine
				self.startObserving(database: database)
				await syncEngine.startup()
			} catch {
				logger.error("Offline: Failed to initialize SQLite database: \(error.localizedDescription)")
			}
		}
	}
	
	/// The database once it's open, for the library that `LibraryState` keeps in it
	func libraryDatabase() async -> OfflineDatabase? {
		await setupTask?.value
		return database
	}
	
	private func startObserving(database: OfflineDatabase) {
		let observation = database.snapshotObservation()
		observationTask = Task { [weak self] in
			do {
				for try await newSnapshot in observation.values(in: database.dbPool) {
					guard let self else { return }
					self.snapshot = newSnapshot
				}
			} catch {
				logger.error("Offline: Snapshot observation failed: \(error.localizedDescription)")
			}
		}
	}
	
	// MARK: - Playback & Settings
	
	/// Changing it replaces offline files in other qualities on the next sync
	public func setAudioQuality(to audioQuality: AudioQuality) {
		guard audioQuality != self.audioQuality else { return }
		self.audioQuality = audioQuality
		Task {
			await syncEngine?.updateAudioQuality(audioQuality)
		}
	}
	
	/// Changing it replaces offline files of tracks with Dolby Atmos on the next sync
	public func setPreferDolbyAtmos(to preferDolbyAtmos: Bool) {
		guard preferDolbyAtmos != self.preferDolbyAtmos else { return }
		self.preferDolbyAtmos = preferDolbyAtmos
		Task {
			await syncEngine?.updatePreferDolbyAtmos(preferDolbyAtmos)
		}
	}
	
	// MARK: - Folder
	
	/// The folder the user picked last time, or the default one if there is none or it's gone
	private static func resolveFolder(storage: AccountStorage) -> (folder: DownloadFolder, accessedURL: URL?) {
		let bookmarkKey = storage.defaultsKey("DownloadFolderBookmark")
		#if os(macOS)
		if let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) {
			var isStale = false
			do {
				let url = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
				let isAccessed = url.startAccessingSecurityScopedResource()
				if isStale, let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
					UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
				}
				return (DownloadFolder(url: url), isAccessed ? url : nil)
			} catch {
				logger.error("Offline: The picked download folder is gone, using the default one: \(error.localizedDescription, privacy: .public)")
			}
		}
		#endif
		return (storage.defaultDownloadFolder, nil)
	}
	
	public var isDefaultFolder: Bool {
		folderURL == defaultFolder.url
	}
	
	/// Moves all downloads to `url`, which must be empty or hold downloads already, and keeps them there.
	/// `url` comes from an open panel, which grants access to it for now. The bookmark keeps that access.
	func moveFolder(to url: URL) async throws(DownloadFolder.Problem) {
		let newFolder = DownloadFolder(url: url)
		guard newFolder.url != folderURL, !isMovingFolder else { return }
		try newFolder.checkUsable()
		
		let isDefault = newFolder == defaultFolder
		var bookmark: Data?
		#if os(macOS)
		if !isDefault {
			do {
				bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
			} catch {
				throw .notWritable(error)
			}
		}
		#endif
		
		isMovingFolder = true
		defer {
			isMovingFolder = false
		}
		await setupTask?.value
		try await syncEngine?.moveFolder(to: newFolder)
		
		folderBookmark = bookmark
		accessedFolderURL?.stopAccessingSecurityScopedResource()
		accessedFolderURL = nil
		folderURL = newFolder.url
	}
	
	// MARK: - All
	
	public func removeAll() {
		Task {
			await syncEngine?.removeAll()
		}
	}
	
	/// Removes all downloads and returns once they're gone, e.g. before the account's database is deleted
	func removeAllAndWait() async {
		await setupTask?.value
		await syncEngine?.removeAll()
	}
	
	// MARK: - Album
	
	private func add(album: Album) async {
		await syncEngine?.addAlbum(album)
	}
	
	private func remove(album: Album) async {
		await syncEngine?.removeAlbum(album)
	}
	
	// MARK: - Playlist
	
	private func syncPlaylist(_ playlist: Playlist) {
		Task {
			await syncEngine?.enqueuePlaylistSync(playlist)
		}
	}
	
	private func add(playlist: Playlist) async {
		await syncEngine?.addPlaylist(playlist)
	}
	
	private func remove(playlist: Playlist) async {
		await syncEngine?.removePlaylist(playlist)
	}
	
	// MARK: - Video
	
	private func add(video: Video) {
		Task {
			await syncEngine?.addVideo(video)
		}
	}
	
	private func remove(video: Video) {
		Task {
			await syncEngine?.removeVideo(video)
		}
	}
	
	// MARK: - By Media ID
	
	/// Only Tidal's items are downloaded, so another provider's ID is never offline
	private func tidalID(_ id: MediaID, _ kind: MediaKind) -> Int? {
		guard id.provider == .tidal, id.kind == kind else { return nil }
		return Int(id.value)
	}
	
	private func tidalUUID(_ id: MediaID) -> String? {
		guard id.provider == .tidal, id.kind == .playlist else { return nil }
		return id.value
	}
	
	func stream(forTrack id: MediaID) async -> AudioStream? {
		guard let trackID = tidalID(id, .track), snapshot.goalTrackIds.contains(trackID), let syncEngine else {
			return nil
		}
		return await syncEngine.stream(for: trackID)
	}
	
	func isOffline(track id: MediaID) -> Bool {
		tidalID(id, .track).map(snapshot.downloadedTrackIds.contains) ?? false
	}
	
	func isOffline(album id: MediaID) -> Bool {
		tidalID(id, .album).map(snapshot.albumIds.contains) ?? false
	}
	
	func isOffline(playlist id: MediaID) -> Bool {
		tidalUUID(id).map(snapshot.playlistIds.contains) ?? false
	}
	
	/// Also true for the videos of offline playlists
	func isOffline(video id: MediaID) -> Bool {
		tidalID(id, .video).map(snapshot.allVideoIds.contains) ?? false
	}
	
	/// Whether the video was made available offline on its own, so removing it is possible
	func isOfflineOnItsOwn(video id: MediaID) -> Bool {
		tidalID(id, .video).map(snapshot.videoIds.contains) ?? false
	}
	
	func getTracks(forAlbum id: MediaID) async -> [MediaTrack]? {
		guard let albumID = tidalID(id, .album) else { return nil }
		return try? await database?.fetchTracks(forAlbumId: albumID)?.map(\.media)
	}
	
	func getItems(forPlaylist id: MediaID) async -> [MediaPlaylistEntry]? {
		guard let uuid = tidalUUID(id) else { return nil }
		return try? await database?.fetchItems(forPlaylistId: uuid)?.map(\.entry)
	}
	
	/// Downloads are made of Tidal's own items, so these load the item first
	func add(album id: MediaID) async {
		guard let albumID = tidalID(id, .album), let album = await session.album(albumId: albumID) else { return }
		await add(album: album)
	}
	
	func remove(album id: MediaID) async {
		guard let albumID = tidalID(id, .album), let album = await session.album(albumId: albumID) else { return }
		await remove(album: album)
	}
	
	func add(playlist id: MediaID) async {
		guard let uuid = tidalUUID(id), let playlist = await session.playlist(playlistId: uuid) else { return }
		await add(playlist: playlist)
	}
	
	func remove(playlist id: MediaID) async {
		guard let uuid = tidalUUID(id), let playlist = await session.playlist(playlistId: uuid) else { return }
		await remove(playlist: playlist)
	}
	
	/// Brings an offline playlist up to date. Nothing for a playlist that isn't offline.
	func syncPlaylist(_ id: MediaID) {
		guard isOffline(playlist: id), let uuid = tidalUUID(id) else { return }
		Task {
			guard let playlist = await session.playlist(playlistId: uuid) else { return }
			syncPlaylist(playlist)
		}
	}
	
	func add(video id: MediaID) async {
		guard let videoID = tidalID(id, .video), let video = await session.video(videoId: videoID) else { return }
		add(video: video)
	}
	
	func remove(video id: MediaID) async {
		guard let videoID = tidalID(id, .video), let video = await session.video(videoId: videoID) else { return }
		remove(video: video)
	}
	
	/// The downloaded file, once the video is offline and downloaded
	func url(forVideo id: MediaID) async -> URL? {
		guard let videoID = tidalID(id, .video), snapshot.allVideoIds.contains(videoID), let syncEngine else {
			return nil
		}
		return await syncEngine.videoURL(for: videoID)
	}
	
	// Useful at startup to check for changes in all Offline Playlists
	public func syncAllOfflinePlaylists() async {
		await setupTask?.value
		await syncEngine?.syncAllPlaylists()
	}
}
