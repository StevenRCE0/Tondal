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
	@ObservationIgnored private var database: OfflineDatabase?
	@ObservationIgnored private var syncEngine: OfflineSyncEngine?
	@ObservationIgnored private var setupTask: Task<Void, Never>?
	@ObservationIgnored private var observationTask: Task<Void, Never>?
	
	@ObservationIgnored @MainActor
	public var uiRefreshFunc: () -> Void = {}
	
	@ObservationIgnored @AppStorage("SaveFavoritesOffline") public var saveFavoritesOffline = false {
		didSet {
			let value = saveFavoritesOffline
			Task {
				await syncEngine?.updateSaveFavoritesOffline(value)
			}
		}
	}
	@ObservationIgnored @AppStorage("offlinePreferDolbyAtmos") public private(set) var preferDolbyAtmos = false
	@ObservationIgnored @AppStorage("offlineAudioQuality") public private(set) var audioQuality = AudioQuality.high
	
	/// Downloads use the offline settings and go to the Downloads folder, the only one the sandbox allows writing to
	public var downloadOptions: DownloadOptions {
		DownloadOptions(audioQuality: audioQuality, preferDolbyAtmos: preferDolbyAtmos, destination: .downloadsDirectory)
	}
	
	/// Whether the offline library is being synced: its media, favorite tracks or playlists
	public private(set) var isSyncing = false
	@ObservationIgnored private var lastSyncingReport = 0
	
	private var snapshot: OfflineSnapshot = .empty
	private var cachedGoalVideos: [Video] = []
	
	public init(session: Session, downloadStatus: DownloadStatus) {
		self.session = session
		
		// Older versions stored the audio quality in the library's config
		if UserDefaults.standard.string(forKey: "offlineAudioQuality") == nil,
		   let configInformation = UserDefaults.standard.dictionary(forKey: "Config Information") as? [String: String],
		   let audioQualityString = configInformation["offlineAudioQuality"],
		   let audioQuality = AudioQuality(rawValue: audioQualityString) {
			self.audioQuality = audioQuality
		}
		
		let initialAudioQuality = AudioQuality(rawValue: UserDefaults.standard.string(forKey: "offlineAudioQuality") ?? "") ?? .high
		let initialPreferDolbyAtmos = UserDefaults.standard.bool(forKey: "offlinePreferDolbyAtmos")
		let initialSaveFavorites = UserDefaults.standard.bool(forKey: "SaveFavoritesOffline")
		
		setupTask = Task { [weak self] in
			do {
				let database = try await OfflineDatabase.open()
				guard let self else { return }
				let syncEngine = OfflineSyncEngine(
					session: session,
					database: database,
					downloadStatus: downloadStatus,
					saveFavoritesOffline: initialSaveFavorites,
					audioQuality: initialAudioQuality,
					preferDolbyAtmos: initialPreferDolbyAtmos,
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
	
	private func startObserving(database: OfflineDatabase) {
		let observation = database.snapshotObservation()
		observationTask = Task { [weak self] in
			do {
				for try await newSnapshot in observation.values(in: database.dbPool) {
					guard let self else { return }
					let videosChanged = newSnapshot.allVideoIds != self.snapshot.allVideoIds
					self.snapshot = newSnapshot
					if videosChanged {
						self.cachedGoalVideos = (try? await database.fetchAllGoalVideos()) ?? []
					}
				}
			} catch {
				logger.error("Offline: Snapshot observation failed: \(error.localizedDescription)")
			}
		}
	}
	
	// MARK: - Playback & Settings
	
	public func stream(for track: Track) async -> AudioStream? {
		guard snapshot.goalTrackIds.contains(track.id),
			  let syncEngine else {
			return nil
		}
		return await syncEngine.stream(for: track.id)
	}
	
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
	
	// MARK: - Planned Goal State Queries
	
	public func numberOfOfflineTracks() async -> Int {
		snapshot.goalTrackIds.count
	}
	
	public func allOfflineTracks() async -> [Track] {
		(try? await database?.fetchAllGoalTracks()) ?? []
	}
	
	public func numberOfOfflineAlbums() async -> Int {
		snapshot.albumIds.count
	}
	
	public func allOfflineAlbums() async -> [Album] {
		(try? await database?.fetchAllAlbums()) ?? []
	}
	
	public func numberOfOfflinePlaylists() async -> Int {
		snapshot.playlistIds.count
	}
	
	public func allOfflinePlaylists() async -> [Playlist] {
		(try? await database?.fetchAllPlaylists()) ?? []
	}
	
	public func isTrackMarkedForOffline(track: Track) async -> Bool {
		snapshot.goalTrackIds.contains(track.id)
	}
	
	// MARK: - Downloaded State Queries
	
	public func offlineTrackIds() -> [Int]? {
		Array(snapshot.downloadedTrackIds)
	}
	
	public func isTrackOffline(track: Track) -> Bool {
		snapshot.downloadedTrackIds.contains(track.id)
	}
	
	// MARK: - All
	
	public func removeAll() {
		saveFavoritesOffline = false
		Task {
			await syncEngine?.removeAll()
		}
	}
	
	// MARK: - Favorite Tracks
	
	public func asyncSyncFavoriteTracks() {
		let enabled = saveFavoritesOffline
		Task {
			await syncEngine?.updateSaveFavoritesOffline(enabled)
			await syncEngine?.enqueueFavoriteTracksSync()
		}
	}
	
	// MARK: - Album
	
	public func isAlbumOffline(album: Album) -> Bool {
		snapshot.albumIds.contains(album.id)
	}
	
	public func getTracks(for album: Album) async -> [Track]? {
		try? await database?.fetchTracks(forAlbumId: album.id)
	}
	
	public func add(album: Album) async {
		await syncEngine?.addAlbum(album)
	}
	
	public func remove(album: Album) async {
		await syncEngine?.removeAlbum(album)
	}
	
	// MARK: - Playlist
	
	public func isPlaylistOffline(playlist: Playlist) -> Bool {
		snapshot.playlistIds.contains(playlist.id)
	}
	
	public func getItems(for playlist: Playlist) async -> [PlaylistItem]? {
		try? await database?.fetchItems(forPlaylistId: playlist.id)
	}
	
	public func getTracks(for playlist: Playlist) async -> [Track]? {
		await getItems(for: playlist)?.compactMap(\.track)
	}
	
	public func syncPlaylist(_ playlist: Playlist) {
		Task {
			await syncEngine?.enqueuePlaylistSync(playlist)
		}
	}
	
	public func add(playlist: Playlist) async {
		await syncEngine?.addPlaylist(playlist)
	}
	
	public func remove(playlist: Playlist) async {
		await syncEngine?.removePlaylist(playlist)
	}
	
	// MARK: - Video
	
	/// In the order they were added, then the ones of offline playlists
	public func allOfflineVideos() -> [Video] {
		cachedGoalVideos
	}
	
	/// Also true for the videos of offline playlists
	public func isVideoOffline(video: Video) -> Bool {
		snapshot.allVideoIds.contains(video.id)
	}
	
	/// Whether the video was made available offline on its own, so removing it is possible
	public func isVideoOfflineOnItsOwn(video: Video) -> Bool {
		snapshot.videoIds.contains(video.id)
	}
	
	/// The downloaded file, once the video is offline and downloaded
	public func url(for video: Video) async -> URL? {
		guard snapshot.allVideoIds.contains(video.id),
			  let syncEngine else {
			return nil
		}
		return await syncEngine.videoURL(for: video.id)
	}
	
	/// The offline file if there is one, otherwise the stream
	public func playbackUrl(for video: Video) async -> URL? {
		if let url = await url(for: video) {
			return url
		}
		return await video.videoUrl(session: session)
	}
	
	public func add(video: Video) {
		Task {
			await syncEngine?.addVideo(video)
		}
	}
	
	public func remove(video: Video) {
		Task {
			await syncEngine?.removeVideo(video)
		}
	}
	
	// Useful at startup to check for changes in all Offline Playlists
	public func syncAllOfflinePlaylistsAndFavoriteTracks() async {
		await setupTask?.value
		await syncEngine?.syncAllPlaylistsAndFavorites()
	}
}
