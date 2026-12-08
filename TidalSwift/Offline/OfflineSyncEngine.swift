//
//  OfflineSyncEngine.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 08.12.26.
//

import Foundation
import OSLog
import TidalSwiftLib

nonisolated private let logger = Logger(category: "OfflineSyncEngine")

/// Dedicated background actor that owns all offline metadata refreshes,
/// bounded-concurrency media downloads, file cleanup, and disk reconciliation.
actor OfflineSyncEngine {
	private enum SyncState {
		case idle
		case running
		case needsResync
	}
	
	private enum FileVariant: Equatable, Sendable {
		case dolbyAtmos
		case stereo(AudioQuality?)
		
		var storageKey: String {
			switch self {
			case .dolbyAtmos:
				return "atmos"
			case .stereo(let quality):
				return quality?.rawValue ?? "legacy"
			}
		}
		
		init(storageKey: String) {
			if storageKey == "atmos" {
				self = .dolbyAtmos
			} else {
				self = .stereo(AudioQuality(rawValue: storageKey))
			}
		}
	}
	
	private struct TrackSyncJob: Sendable {
		let trackId: Int
		let title: String
		let wantedVariant: FileVariant
		let existingRecord: DownloadedTrackRecord?
	}
	
	private struct VideoSyncJob: Sendable {
		let videoId: Int
		let title: String
	}
	
	private struct PlaylistSyncJob: Sendable {
		let id: String
		let title: String
	}
	
	private let session: Session
	private let database: OfflineDatabase
	private let downloadStatus: DownloadStatus
	private let artworkCache: ArtworkCache
	
	private let mainPath = "TidalSwift Offline Library"
	private var videosPath: String { "\(mainPath)/Videos" }
	private let dolbyAtmosFileMarker = "atmos"
	private let maxConcurrentTrackDownloads = 3
	
	private var saveFavoritesOffline: Bool
	private var audioQuality: AudioQuality
	private var preferDolbyAtmos: Bool
	
	private var mediaSyncState: SyncState = .idle {
		didSet { reportSyncing() }
	}
	private var mediaSyncTask: Task<Void, Never>?
	
	private var favSyncState: SyncState = .idle {
		didSet { reportSyncing() }
	}
	private var favSyncTask: Task<Void, Never>?
	
	private var playlistsToSync: [PlaylistSyncJob] = []
	private var playlistSyncRunning = false {
		didSet { reportSyncing() }
	}
	
	/// Told whether any sync runs. The number orders the reports, which reach the main actor in separate tasks.
	private let onSyncingChange: @MainActor @Sendable (_ number: Int, _ isSyncing: Bool) -> Void
	private var isSyncing = false
	private var syncingReportNumber = 0
	private var playlistSyncTask: Task<Void, Never>?
	
	private var hasReconciledDisk = false
	
	init(
		session: Session,
		database: OfflineDatabase,
		downloadStatus: DownloadStatus,
		artworkCache: ArtworkCache = .shared,
		saveFavoritesOffline: Bool,
		audioQuality: AudioQuality,
		preferDolbyAtmos: Bool,
		onSyncingChange: @escaping @MainActor @Sendable (_ number: Int, _ isSyncing: Bool) -> Void = { _, _ in }
	) {
		self.session = session
		self.database = database
		self.downloadStatus = downloadStatus
		self.artworkCache = artworkCache
		self.saveFavoritesOffline = saveFavoritesOffline
		self.audioQuality = audioQuality
		self.preferDolbyAtmos = preferDolbyAtmos
		self.onSyncingChange = onSyncingChange
	}
	
	private func reportSyncing() {
		let syncing = mediaSyncState != .idle || favSyncState != .idle || playlistSyncRunning
		guard syncing != isSyncing else { return }
		isSyncing = syncing
		syncingReportNumber += 1
		let number = syncingReportNumber
		let onSyncingChange = onSyncingChange
		Task { @MainActor in
			onSyncingChange(number, syncing)
		}
	}
	
	// MARK: - Configuration Updates
	
	func updateSaveFavoritesOffline(_ enabled: Bool) {
		saveFavoritesOffline = enabled
	}
	
	func updateAudioQuality(_ quality: AudioQuality) {
		guard quality != audioQuality else { return }
		audioQuality = quality
		enqueueMediaSync()
	}
	
	func updatePreferDolbyAtmos(_ prefer: Bool) {
		guard prefer != preferDolbyAtmos else { return }
		preferDolbyAtmos = prefer
		enqueueMediaSync()
	}
	
	// MARK: - Public Operations
	
	func startup() {
		Self.ensureMainDirectoryExists(mainPath: mainPath)
		enqueueMediaSync()
	}
	
	func syncAllPlaylistsAndFavorites() async {
		let jobs: [PlaylistSyncJob] = await MainActor.run { [database] in
			// Fetch asynchronously below if needed
			_ = database
			return []
		}
		_ = jobs
		let playlists = (try? await database.fetchAllPlaylists()) ?? []
		let playlistJobs: [PlaylistSyncJob] = await MainActor.run {
			playlists.map { PlaylistSyncJob(id: $0.id, title: $0.title) }
		}
		for job in playlistJobs {
			enqueuePlaylistJob(job)
		}
		enqueueFavoriteTracksSync()
	}
	
	func enqueueMediaSync() {
		switch mediaSyncState {
		case .idle:
			mediaSyncState = .running
			mediaSyncTask = Task { [weak self] in
				await self?.runMediaSyncLoop()
			}
		case .running:
			mediaSyncState = .needsResync
		case .needsResync:
			break
		}
	}
	
	func enqueueFavoriteTracksSync() {
		switch favSyncState {
		case .idle:
			favSyncState = .running
			favSyncTask = Task { [weak self] in
				await self?.runFavoriteTracksSyncLoop()
			}
		case .running:
			favSyncState = .needsResync
		case .needsResync:
			break
		}
	}
	
	func enqueuePlaylistSync(_ playlist: Playlist) async {
		let job = await MainActor.run {
			PlaylistSyncJob(id: playlist.id, title: playlist.title)
		}
		enqueuePlaylistJob(job)
	}
	
	private func enqueuePlaylistJob(_ job: PlaylistSyncJob) {
		if !playlistsToSync.contains(where: { $0.id == job.id }) {
			playlistsToSync.append(job)
		}
		if !playlistSyncRunning {
			playlistSyncRunning = true
			playlistSyncTask = Task { [weak self] in
				await self?.runPlaylistSyncLoop()
			}
		}
	}
	
	func addAlbum(_ album: Album) async {
		let (albumId, albumTitle) = await MainActor.run { (album.id, album.title) }
		if (try? await database.containsAlbum(id: albumId)) == true {
			logger.error("Album \(albumTitle) is offline already. This suggests a bug.")
			return
		}
		guard let tracks = await session.albumTracks(albumId: albumId) else {
			return
		}
		do {
			try await database.saveAlbum(album, tracks: tracks)
			enqueueMediaSync()
		} catch {
			logger.error("Offline: Failed to save album \(albumTitle): \(error.localizedDescription)")
		}
	}
	
	func removeAlbum(_ album: Album) async {
		let (albumId, albumTitle) = await MainActor.run { (album.id, album.title) }
		do {
			try await database.removeAlbum(id: albumId)
			enqueueMediaSync()
		} catch {
			logger.error("Offline: Failed to remove album \(albumTitle): \(error.localizedDescription)")
		}
	}
	
	func addPlaylist(_ playlist: Playlist) async {
		let (playlistId, playlistTitle) = await MainActor.run { (playlist.id, playlist.title) }
		do {
			try await database.addPlaylist(playlist)
			enqueuePlaylistJob(PlaylistSyncJob(id: playlistId, title: playlistTitle))
		} catch {
			logger.error("Offline: Failed to add playlist \(playlistTitle): \(error.localizedDescription)")
		}
	}
	
	func removePlaylist(_ playlist: Playlist) async {
		let (playlistId, playlistTitle) = await MainActor.run { (playlist.id, playlist.title) }
		do {
			try await database.removePlaylist(id: playlistId)
			enqueueMediaSync()
		} catch {
			logger.error("Offline: Failed to remove playlist \(playlistTitle): \(error.localizedDescription)")
		}
	}
	
	func addVideo(_ video: Video) async {
		let videoTitle = await MainActor.run { video.title }
		do {
			try await database.addVideo(video)
			enqueueMediaSync()
		} catch {
			logger.error("Offline: Failed to add video \(videoTitle): \(error.localizedDescription)")
		}
	}
	
	func removeVideo(_ video: Video) async {
		let (videoId, videoTitle) = await MainActor.run { (video.id, video.title) }
		do {
			try await database.removeVideo(id: videoId)
			enqueueMediaSync()
		} catch {
			logger.error("Offline: Failed to remove video \(videoTitle): \(error.localizedDescription)")
		}
	}
	
	func removeAll() async {
		mediaSyncTask?.cancel()
		favSyncTask?.cancel()
		playlistSyncTask?.cancel()
		
		mediaSyncState = .idle
		favSyncState = .idle
		playlistSyncRunning = false
		playlistsToSync.removeAll()
		saveFavoritesOffline = false
		
		do {
			try await database.clearAllGoalState()
		} catch {
			logger.error("Offline: Failed to clear database: \(error.localizedDescription)")
		}
		enqueueMediaSync()
	}
	
	func stream(for trackId: Int) async -> AudioStream? {
		guard let record = try? await database.fetchDownloadedTrack(id: trackId),
			  let fileURL = Self.buildPath(parentFolder: mainPath, name: record.fileName, pathExtension: nil),
			  FileManager.default.fileExists(atPath: fileURL.path) else {
			return nil
		}
		let variant = FileVariant(storageKey: record.variant)
		return await MainActor.run {
			AudioStream(
				url: fileURL,
				pathExtension: fileURL.pathExtension,
				isDolbyAtmos: variant == .dolbyAtmos
			)
		}
	}
	
	func videoURL(for videoId: Int) async -> URL? {
		guard let record = try? await database.fetchDownloadedVideo(id: videoId),
			  let fileURL = Self.buildPath(parentFolder: videosPath, name: record.fileName, pathExtension: nil),
			  FileManager.default.fileExists(atPath: fileURL.path) else {
			return nil
		}
		return fileURL
	}
	
	// MARK: - Sync Loops
	
	private func runFavoriteTracksSyncLoop() async {
		while !Task.isCancelled {
			let shouldSave = saveFavoritesOffline
			var tracks: [Track] = []
			if shouldSave {
				if let favTracks = await session.favorites?.tracks() {
					tracks = await MainActor.run { favTracks.map { $0.item } }
				} else {
					logger.error("Offline: Error while synchronizing Favorite Tracks")
					favSyncState = .idle
					return
				}
			}
			if !saveFavoritesOffline {
				tracks = []
			}
			do {
				try await database.replaceFavoriteTracks(tracks)
				logger.debug("Favorite Tracks synchronized")
			} catch {
				logger.error("Offline: Failed to persist favorite tracks: \(error.localizedDescription)")
			}
			
			if favSyncState == .needsResync && !Task.isCancelled {
				favSyncState = .running
			} else {
				favSyncState = .idle
				enqueueMediaSync()
				return
			}
		}
		favSyncState = .idle
	}
	
	private func runPlaylistSyncLoop() async {
		while !playlistsToSync.isEmpty && !Task.isCancelled {
			let playlist = playlistsToSync.removeFirst()
			logger.debug("Sync Playlist: \(playlist.title)")
			
			let exists = (try? await database.containsPlaylist(id: playlist.id)) ?? false
			if exists {
				if let items = await session.playlistItems(playlistId: playlist.id) {
					do {
						try await database.replacePlaylistItems(playlistId: playlist.id, items: items)
					} catch {
						logger.error("Offline: Failed to persist playlist items for \(playlist.title): \(error.localizedDescription)")
					}
				} else {
					logger.error("Offline: Couldn't load playlist items for \(playlist.title) from Tidal API.")
				}
			}
		}
		
		playlistSyncRunning = false
		if !Task.isCancelled {
			enqueueMediaSync()
		}
	}
	
	private func runMediaSyncLoop() async {
		let task = await MainActor.run {
			downloadStatus.startTask(title: "Offline Sync")
		}
		defer {
			Task { @MainActor in
				downloadStatus.finishTask(task)
			}
		}
		
		while !Task.isCancelled {
			await reconcileDiskIfNeeded()
			await syncTracks(task: task)
			if !Task.isCancelled {
				await syncVideos(task: task)
			}
			if !Task.isCancelled {
				await prefetchOfflineArtworks()
			}
			
			if mediaSyncState == .needsResync && !Task.isCancelled {
				mediaSyncState = .running
				logger.debug("Something changed. Restarting Sync")
			} else {
				mediaSyncState = .idle
				logger.debug("--- Finished Sync ---")
				return
			}
		}
		mediaSyncState = .idle
	}
	
	// MARK: - Track Sync (Bounded Concurrency)
	
	private func syncTracks(task: DownloadTask) async {
		let goalTracks: [Track]
		let downloaded: [Int: DownloadedTrackRecord]
		do {
			goalTracks = try await database.fetchAllGoalTracks()
			downloaded = try await database.fetchDownloadedTracks()
		} catch {
			logger.error("Offline: Failed to read track state from SQLite: \(error.localizedDescription)")
			return
		}
		
		let quality = audioQuality
		let atmos = preferDolbyAtmos
		let trackInfos: [(id: Int, title: String, track: Track, wanted: FileVariant)] = await MainActor.run {
			goalTracks.map { track in
				let wanted: FileVariant = (track.hasDolbyAtmos && (atmos || !track.hasStereo)) ? .dolbyAtmos : .stereo(quality)
				return (track.id, track.title, track, wanted)
			}
		}
		
		let goalTrackIds = Set(trackInfos.map(\.id))
		let removedIds = downloaded.keys.filter { !goalTrackIds.contains($0) }
		if !removedIds.isEmpty {
			for trackId in removedIds {
				if let record = downloaded[trackId],
				   let url = Self.buildPath(parentFolder: mainPath, name: record.fileName, pathExtension: nil) {
					try? FileManager.default.removeItem(at: url)
				}
			}
			try? await database.removeDownloadedTracks(ids: removedIds)
		}
		
		var toAdd: [(TrackSyncJob, Track)] = []
		for info in trackInfos {
			if let existing = downloaded[info.id],
			   let existingURL = Self.buildPath(parentFolder: mainPath, name: existing.fileName, pathExtension: nil),
			   FileManager.default.fileExists(atPath: existingURL.path),
			   FileVariant(storageKey: existing.variant) == info.wanted {
				continue
			}
			let job = TrackSyncJob(
				trackId: info.id,
				title: info.title,
				wantedVariant: info.wanted,
				existingRecord: downloaded[info.id]
			)
			toAdd.append((job, info.track))
		}
		
		guard !toAdd.isEmpty else {
			await MainActor.run { task.track = nil }
			return
		}
		
		let total = toAdd.count
		var completed = 0
		
		await withTaskGroup(of: Void.self) { group in
			var iterator = toAdd.makeIterator()
			for _ in 0..<min(maxConcurrentTrackDownloads, total) {
				if let next = iterator.next() {
					let index = completed + 1
					group.addTask { [self] in
						await self.downloadTrackWithBackoff(job: next.0, track: next.1, task: task, index: index, total: total)
					}
				}
			}
			while await group.next() != nil {
				completed += 1
				if Task.isCancelled {
					group.cancelAll()
					break
				}
				if let next = iterator.next() {
					let index = min(completed + 1, total)
					group.addTask { [self] in
						await self.downloadTrackWithBackoff(job: next.0, track: next.1, task: task, index: index, total: total)
					}
				}
			}
		}
		
		await MainActor.run {
			task.track = nil
		}
	}
	
	private func downloadTrackWithBackoff(
		job: TrackSyncJob,
		track: Track,
		task: DownloadTask,
		index: Int,
		total: Int
	) async {
		guard !Task.isCancelled else { return }
		
		await MainActor.run {
			task.track = DownloadTask.Step(title: job.title, index: index, count: total)
		}
		
		let maxAttempts = 3
		for attempt in 0..<maxAttempts {
			if Task.isCancelled { return }
			if attempt > 0 {
				let delayMs = 750 * (1 << (attempt - 1))
				try? await Task.sleep(for: .milliseconds(delayMs))
				if Task.isCancelled { return }
			}
			
			guard let stream = await track.audioStream(session: session, audioQuality: audioQuality, preferDolbyAtmos: preferDolbyAtmos) else {
				if attempt == maxAttempts - 1 {
					logger.error("Offline: Couldn't get Audio URL for \(job.title)")
				}
				continue
			}
			
			let (isAtmos, pathExtension) = await MainActor.run {
				(stream.isDolbyAtmos, stream.pathExtension)
			}
			let streamVariant: FileVariant = isAtmos ? .dolbyAtmos : .stereo(audioQuality)
			if let existingRecord = job.existingRecord,
			   FileVariant(storageKey: existingRecord.variant) == streamVariant,
			   let existingURL = Self.buildPath(parentFolder: mainPath, name: existingRecord.fileName, pathExtension: nil),
			   FileManager.default.fileExists(atPath: existingURL.path) {
				return
			}
			
			let marker = isAtmos ? dolbyAtmosFileMarker : audioQuality.rawValue.lowercased()
			let baseName = "\(job.trackId).\(marker)"
			guard let destination = Self.buildPath(parentFolder: mainPath, name: baseName, pathExtension: pathExtension) else {
				logger.error("Offline: Error building path for \(job.title)")
				return
			}
			
			do {
				try await stream.download(to: destination)
				if let existingRecord = job.existingRecord,
				   let oldURL = Self.buildPath(parentFolder: mainPath, name: existingRecord.fileName, pathExtension: nil),
				   oldURL.standardizedFileURL != destination.standardizedFileURL {
					try? FileManager.default.removeItem(at: oldURL)
				}
				try await database.upsertDownloadedTrack(
					trackId: job.trackId,
					variant: streamVariant.storageKey,
					fileName: destination.lastPathComponent
				)
				logger.debug("Finished Download of \(job.title)")
				return
			} catch {
				if Task.isCancelled { return }
				if attempt == maxAttempts - 1 {
					logger.error("Offline: Network error downloading \(job.title): \(error.localizedDescription)")
				}
			}
		}
	}
	
	// MARK: - Video Sync
	
	private func syncVideos(task: DownloadTask) async {
		let goalVideos: [Video]
		let downloaded: [Int: DownloadedVideoRecord]
		do {
			goalVideos = try await database.fetchAllGoalVideos()
			downloaded = try await database.fetchDownloadedVideos()
		} catch {
			logger.error("Offline: Failed to read video state from SQLite: \(error.localizedDescription)")
			return
		}
		
		let videoInfos: [(job: VideoSyncJob, video: Video)] = await MainActor.run {
			goalVideos.map { (VideoSyncJob(videoId: $0.id, title: $0.title), $0) }
		}
		
		let goalVideoIds = Set(videoInfos.map(\.job.videoId))
		let removedIds = downloaded.keys.filter { !goalVideoIds.contains($0) }
		if !removedIds.isEmpty {
			for videoId in removedIds {
				if let record = downloaded[videoId],
				   let url = Self.buildPath(parentFolder: videosPath, name: record.fileName, pathExtension: nil) {
					try? FileManager.default.removeItem(at: url)
				}
			}
			try? await database.removeDownloadedVideos(ids: removedIds)
		}
		
		let toAdd = videoInfos.filter { info in
			guard let existing = downloaded[info.job.videoId],
				  let url = Self.buildPath(parentFolder: videosPath, name: existing.fileName, pathExtension: nil) else {
				return true
			}
			return !FileManager.default.fileExists(atPath: url.path)
		}
		
		for (index, item) in toAdd.enumerated() {
			if Task.isCancelled { break }
			let job = item.job
			let video = item.video
			await MainActor.run {
				task.video = DownloadTask.Step(title: job.title, index: index + 1, count: toAdd.count)
				task.progress = nil
			}
			guard let url = await video.videoUrl(session: session) else {
				logger.error("Offline: Couldn't get Video URL for \(job.title)")
				continue
			}
			guard let destination = Self.buildPath(parentFolder: videosPath, name: String(job.videoId), pathExtension: "mp4") else {
				continue
			}
			do {
				try await HLSDownloader.download(url, to: destination, tags: nil) { progress in
					Task { @MainActor in
						task.progress = progress
					}
				}
				try await database.upsertDownloadedVideo(videoId: job.videoId, fileName: destination.lastPathComponent)
				logger.debug("Finished Download of video \(job.title)")
			} catch {
				if Task.isCancelled { break }
				logger.error("Offline: Error downloading video \(job.title): \(error.localizedDescription)")
			}
		}
		
		await MainActor.run {
			task.video = nil
			task.progress = nil
		}
	}
	
	// MARK: - Artwork Pre-caching
	
	private func prefetchOfflineArtworks() async {
		let albums = (try? await database.fetchAllAlbums()) ?? []
		let playlists = (try? await database.fetchAllPlaylists()) ?? []
		let tracks = (try? await database.fetchAllGoalTracks()) ?? []
		let videos = (try? await database.fetchAllGoalVideos()) ?? []
		
		let urls: [URL] = await MainActor.run {
			var collected: [URL] = []
			for album in albums {
				if let url = album.getCoverUrl(session: session, resolution: 640) { collected.append(url) }
				if let url = album.getCoverUrl(session: session, resolution: 1280) { collected.append(url) }
			}
			for playlist in playlists {
				if let url = playlist.imageUrl(session: session, resolution: 750) { collected.append(url) }
			}
			var seenAlbumIds = Set<Int>()
			var trackCoverCount = 0
			for track in tracks {
				guard seenAlbumIds.insert(track.album.id).inserted else { continue }
				if let url = track.getCoverUrl(session: session, resolution: 80) { collected.append(url) }
				if let url = track.getCoverUrl(session: session, resolution: 320) { collected.append(url) }
				trackCoverCount += 1
				if trackCoverCount >= 200 { break }
			}
			for video in videos {
				if let url = video.imageUrl(session: session, resolution: 320) { collected.append(url) }
			}
			return collected
		}
		await artworkCache.prefetch(urls: urls)
	}
	
	// MARK: - Startup Disk Reconciliation
	
	private func reconcileDiskIfNeeded() async {
		guard !hasReconciledDisk else { return }
		hasReconciledDisk = true
		
		let now = Date().timeIntervalSince1970
		if let mainFolder = Self.buildPath(parentFolder: nil, name: mainPath, pathExtension: nil),
		   let contents = try? FileManager.default.contentsOfDirectory(at: mainFolder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
			var byTrackId: [Int: [URL]] = [:]
			for url in contents {
				if let idString = url.lastPathComponent.split(separator: ".").first, let id = Int(idString) {
					byTrackId[id, default: []].append(url)
				}
			}
			var records: [DownloadedTrackRecord] = []
			for (trackId, urls) in byTrackId {
				guard let url = urls.first else { continue }
				let variant = Self.fileVariant(from: url)
				records.append(DownloadedTrackRecord(
					trackId: trackId,
					variant: variant.storageKey,
					fileName: url.lastPathComponent,
					downloadedAt: now
				))
			}
			try? await database.replaceAllDownloadedTracks(records)
		}
		
		if let videosFolder = Self.buildPath(parentFolder: mainPath, name: "Videos", pathExtension: nil),
		   FileManager.default.fileExists(atPath: videosFolder.path),
		   let contents = try? FileManager.default.contentsOfDirectory(at: videosFolder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
			var records: [DownloadedVideoRecord] = []
			for url in contents where url.pathExtension == "mp4" {
				if let id = Int(url.deletingPathExtension().lastPathComponent) {
					records.append(DownloadedVideoRecord(
						videoId: id,
						fileName: url.lastPathComponent,
						downloadedAt: now
					))
				}
			}
			try? await database.replaceAllDownloadedVideos(records)
		}
	}
	
	// MARK: - Helpers
	
	private static func ensureMainDirectoryExists(mainPath: String) {
		guard let path = buildPath(parentFolder: nil, name: mainPath, pathExtension: nil) else { return }
		if !FileManager.default.fileExists(atPath: path.path) {
			try? FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
		}
	}
	
	private static func fileVariant(from url: URL) -> FileVariant {
		let marker = url.deletingPathExtension().pathExtension
		if marker == "atmos" {
			return .dolbyAtmos
		}
		if let quality = AudioQuality(rawValue: marker.uppercased()) {
			return .stereo(quality)
		}
		return .stereo(url.pathExtension == "flac" ? .high : nil)
	}
	
	private static func buildPath(parentFolder: String?, name: String, pathExtension: String?) -> URL? {
		guard var path = try? FileManager.default.url(for: .musicDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else {
			return nil
		}
		if let parentFolder {
			path.appendPathComponent(parentFolder)
		}
		path.appendPathComponent(name.replacingOccurrences(of: "/", with: ":"))
		if let pathExtension {
			path.appendPathExtension(pathExtension)
		}
		return path
	}
}
