//
//  OfflineDatabase.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 08.12.26.
//

import Foundation
import GRDB
import OSLog
import TidalSwiftLib

nonisolated private let logger = Logger(category: "OfflineDatabase")

nonisolated struct OfflineSnapshot: Sendable, Equatable {
	let albumIds: Set<Int>
	let playlistIds: Set<String>
	let videoIds: Set<Int>
	let playlistVideoIds: Set<Int>
	let goalTrackIds: Set<Int>
	let downloadedTrackIds: Set<Int>
	let downloadedVideoIds: Set<Int>
	
	static let empty = OfflineSnapshot(
		albumIds: [],
		playlistIds: [],
		videoIds: [],
		playlistVideoIds: [],
		goalTrackIds: [],
		downloadedTrackIds: [],
		downloadedVideoIds: []
	)
	
	var allVideoIds: Set<Int> {
		videoIds.union(playlistVideoIds)
	}
}

nonisolated struct DownloadedTrackRecord: Sendable, Equatable {
	let trackId: Int
	let variant: String
	let fileName: String
	let downloadedAt: Double
}

nonisolated struct DownloadedVideoRecord: Sendable, Equatable {
	let videoId: Int
	let fileName: String
	let downloadedAt: Double
}

/// Thread-safe SQLite store backed by GRDB `DatabasePool`.
/// Stores only concrete goal state and concrete downloaded file records.
nonisolated final class OfflineDatabase: Sendable {
	let dbPool: DatabasePool
	
	@concurrent
	static func open() async throws -> OfflineDatabase {
		try OfflineDatabase()
	}
	
	init() throws {
		let dbURL = try Self.databaseURL()
		var config = Configuration()
		config.prepareDatabase { db in
			try db.execute(sql: "PRAGMA foreign_keys = ON")
		}
		dbPool = try DatabasePool(path: dbURL.path, configuration: config)
		try Self.migrator.migrate(dbPool)
		Self.cleanupLegacyUserDefaults()
	}
	
	private static func databaseURL() throws -> URL {
		let appSupport = try FileManager.default.url(
			for: .applicationSupportDirectory,
			in: .userDomainMask,
			appropriateFor: nil,
			create: true
		)
		let folder = appSupport.appendingPathComponent("TidalSwift", isDirectory: true)
		if !FileManager.default.fileExists(atPath: folder.path) {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		}
		var dbURL = folder.appendingPathComponent("offline.sqlite")
		var resourceValues = URLResourceValues()
		resourceValues.isExcludedFromBackup = true
		try? dbURL.setResourceValues(resourceValues)
		return dbURL
	}
	
	private static func cleanupLegacyUserDefaults() {
		let legacyKeys = [
			"OfflineDB:Tracks",
			"OfflineDB:FavoriteTracks",
			"OfflineDB:Albums",
			"OfflineDB:AlbumTracks",
			"OfflineDB:Playlists",
			"OfflineDB:PlaylistItems",
			"OfflineDB:PlaylistTracks",
			"OfflineDB:Videos"
		]
		for key in legacyKeys {
			UserDefaults.standard.removeObject(forKey: key)
		}
	}
	
	private static var migrator: DatabaseMigrator {
		var migrator = DatabaseMigrator()
		migrator.registerMigration("v1_initial_offline_schema") { db in
			try db.create(table: "offline_favorite_track") { t in
				t.primaryKey("track_id", .integer)
				t.column("position", .integer).notNull()
				t.column("payload", .blob).notNull()
			}
			
			try db.create(table: "offline_album") { t in
				t.primaryKey("album_id", .integer)
				t.column("payload", .blob).notNull()
				t.column("added_at", .double).notNull()
			}
			
			try db.create(table: "offline_album_track") { t in
				t.column("album_id", .integer).notNull().references("offline_album", column: "album_id", onDelete: .cascade)
				t.column("track_id", .integer).notNull()
				t.column("position", .integer).notNull()
				t.column("payload", .blob).notNull()
				t.primaryKey(["album_id", "track_id"])
			}
			
			try db.create(table: "offline_playlist") { t in
				t.primaryKey("playlist_uuid", .text)
				t.column("payload", .blob).notNull()
				t.column("added_at", .double).notNull()
			}
			
			try db.create(table: "offline_playlist_item") { t in
				t.column("playlist_uuid", .text).notNull().references("offline_playlist", column: "playlist_uuid", onDelete: .cascade)
				t.column("position", .integer).notNull()
				t.column("media_id", .integer).notNull()
				t.column("kind", .text).notNull()
				t.column("payload", .blob).notNull()
				t.primaryKey(["playlist_uuid", "position"])
			}
			
			try db.create(table: "offline_video") { t in
				t.primaryKey("video_id", .integer)
				t.column("payload", .blob).notNull()
				t.column("added_at", .double).notNull()
			}
			
			try db.create(table: "downloaded_track") { t in
				t.primaryKey("track_id", .integer)
				t.column("variant", .text).notNull()
				t.column("file_name", .text).notNull()
				t.column("downloaded_at", .double).notNull()
			}
			
			try db.create(table: "downloaded_video") { t in
				t.primaryKey("video_id", .integer)
				t.column("file_name", .text).notNull()
				t.column("downloaded_at", .double).notNull()
			}
		}
		return migrator
	}
	
	// MARK: - Snapshot Observation
	
	func snapshotObservation() -> ValueObservation<ValueReducers.Fetch<OfflineSnapshot>> {
		ValueObservation.tracking { db in
			try Self.fetchSnapshot(db)
		}
	}
	
	private static func fetchSnapshot(_ db: Database) throws -> OfflineSnapshot {
		let albumIds = try Set(Int.fetchAll(db, sql: "SELECT album_id FROM offline_album"))
		let playlistIds = try Set(String.fetchAll(db, sql: "SELECT playlist_uuid FROM offline_playlist"))
		let videoIds = try Set(Int.fetchAll(db, sql: "SELECT video_id FROM offline_video"))
		let playlistVideoIds = try Set(Int.fetchAll(db, sql: "SELECT DISTINCT media_id FROM offline_playlist_item WHERE kind = 'video'"))
		
		let favTrackIds = try Int.fetchAll(db, sql: "SELECT track_id FROM offline_favorite_track")
		let albumTrackIds = try Int.fetchAll(db, sql: "SELECT DISTINCT track_id FROM offline_album_track")
		let playlistTrackIds = try Int.fetchAll(db, sql: "SELECT DISTINCT media_id FROM offline_playlist_item WHERE kind = 'track'")
		let goalTrackIds = Set(favTrackIds).union(albumTrackIds).union(playlistTrackIds)
		
		let downloadedTrackIds = try Set(Int.fetchAll(db, sql: "SELECT track_id FROM downloaded_track"))
		let downloadedVideoIds = try Set(Int.fetchAll(db, sql: "SELECT video_id FROM downloaded_video"))
		
		return OfflineSnapshot(
			albumIds: albumIds,
			playlistIds: playlistIds,
			videoIds: videoIds,
			playlistVideoIds: playlistVideoIds,
			goalTrackIds: goalTrackIds,
			downloadedTrackIds: downloadedTrackIds,
			downloadedVideoIds: downloadedVideoIds
		)
	}
	
	// MARK: - Goal State Reads
	
	@MainActor
	func fetchAllGoalTracks() async throws -> [Track] {
		let (directPayloads, playlistPayloads) = try await dbPool.read { db -> ([Data], [Data]) in
			let favPayloads = try Data.fetchAll(db, sql: "SELECT payload FROM offline_favorite_track ORDER BY position ASC")
			let albumPayloads = try Data.fetchAll(db, sql: "SELECT payload FROM offline_album_track ORDER BY album_id ASC, position ASC")
			let playlistPayloads = try Data.fetchAll(db, sql: "SELECT payload FROM offline_playlist_item WHERE kind = 'track' ORDER BY playlist_uuid ASC, position ASC")
			return (favPayloads + albumPayloads, playlistPayloads)
		}
		let decoder = JSONDecoder()
		var seen = Set<Int>()
		var result: [Track] = []
		for data in directPayloads {
			if let track = try? decoder.decode(Track.self, from: data), track.isPlayable, seen.insert(track.id).inserted {
				result.append(track)
			}
		}
		for data in playlistPayloads {
			if let item = try? decoder.decode(PlaylistItem.self, from: data),
			   let track = item.track,
			   track.isPlayable,
			   seen.insert(track.id).inserted {
				result.append(track)
			}
		}
		return result
	}
	
	@MainActor
	func fetchAllGoalVideos() async throws -> [Video] {
		let (videoPayloads, playlistPayloads) = try await dbPool.read { db -> ([Data], [Data]) in
			let videoPayloads = try Data.fetchAll(db, sql: "SELECT payload FROM offline_video ORDER BY added_at ASC")
			let playlistPayloads = try Data.fetchAll(db, sql: "SELECT payload FROM offline_playlist_item WHERE kind = 'video' ORDER BY playlist_uuid ASC, position ASC")
			return (videoPayloads, playlistPayloads)
		}
		let decoder = JSONDecoder()
		var seen = Set<Int>()
		var result: [Video] = []
		for data in videoPayloads {
			if let video = try? decoder.decode(Video.self, from: data), seen.insert(video.id).inserted {
				result.append(video)
			}
		}
		for data in playlistPayloads {
			if let item = try? decoder.decode(PlaylistItem.self, from: data),
			   let video = item.video,
			   seen.insert(video.id).inserted {
				result.append(video)
			}
		}
		return result
	}
	
	@MainActor
	func fetchAllAlbums() async throws -> [Album] {
		let payloads = try await dbPool.read { db in
			try Data.fetchAll(db, sql: "SELECT payload FROM offline_album ORDER BY added_at ASC")
		}
		let decoder = JSONDecoder()
		return payloads.compactMap { try? decoder.decode(Album.self, from: $0) }
	}
	
	@MainActor
	func fetchTracks(forAlbumId albumId: Int) async throws -> [Track]? {
		let payloads: [Data]? = try await dbPool.read { db in
			let exists = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM offline_album WHERE album_id = ?)", arguments: [albumId]) ?? false
			guard exists else { return nil }
			return try Data.fetchAll(db, sql: "SELECT payload FROM offline_album_track WHERE album_id = ? ORDER BY position ASC", arguments: [albumId])
		}
		guard let payloads else { return nil }
		let decoder = JSONDecoder()
		return payloads.compactMap { try? decoder.decode(Track.self, from: $0) }
	}
	
	@MainActor
	func fetchAllPlaylists() async throws -> [Playlist] {
		let payloads = try await dbPool.read { db in
			try Data.fetchAll(db, sql: "SELECT payload FROM offline_playlist ORDER BY added_at ASC")
		}
		let decoder = JSONDecoder()
		return payloads.compactMap { try? decoder.decode(Playlist.self, from: $0) }
	}
	
	@MainActor
	func fetchItems(forPlaylistId playlistId: String) async throws -> [PlaylistItem]? {
		let payloads: [Data]? = try await dbPool.read { db in
			let exists = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM offline_playlist WHERE playlist_uuid = ?)", arguments: [playlistId]) ?? false
			guard exists else { return nil }
			return try Data.fetchAll(db, sql: "SELECT payload FROM offline_playlist_item WHERE playlist_uuid = ? ORDER BY position ASC", arguments: [playlistId])
		}
		guard let payloads else { return nil }
		let decoder = JSONDecoder()
		return payloads.compactMap { try? decoder.decode(PlaylistItem.self, from: $0) }
	}
	
	func containsPlaylist(id: String) async throws -> Bool {
		try await dbPool.read { db in
			try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM offline_playlist WHERE playlist_uuid = ?)", arguments: [id]) ?? false
		}
	}
	
	func containsAlbum(id: Int) async throws -> Bool {
		try await dbPool.read { db in
			try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM offline_album WHERE album_id = ?)", arguments: [id]) ?? false
		}
	}
	
	// MARK: - Goal State Writes
	
	@MainActor
	func replaceFavoriteTracks(_ tracks: [Track]) async throws {
		let encoder = JSONEncoder()
		let rows: [(Int, Int, Data)] = tracks.enumerated().compactMap { index, track in
			guard let data = try? encoder.encode(track) else { return nil }
			return (track.id, index, data)
		}
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM offline_favorite_track")
			for (trackId, position, data) in rows {
				try db.execute(
					sql: "INSERT OR REPLACE INTO offline_favorite_track (track_id, position, payload) VALUES (?, ?, ?)",
					arguments: [trackId, position, data]
				)
			}
		}
	}
	
	@MainActor
	func saveAlbum(_ album: Album, tracks: [Track]) async throws {
		let encoder = JSONEncoder()
		let albumData = try encoder.encode(album)
		let albumId = album.id
		let trackRows: [(Int, Int, Data)] = tracks.enumerated().compactMap { index, track in
			guard let data = try? encoder.encode(track) else { return nil }
			return (track.id, index, data)
		}
		let now = Date().timeIntervalSince1970
		try await dbPool.write { db in
			try db.execute(
				sql: "INSERT OR REPLACE INTO offline_album (album_id, payload, added_at) VALUES (?, ?, ?)",
				arguments: [albumId, albumData, now]
			)
			try db.execute(sql: "DELETE FROM offline_album_track WHERE album_id = ?", arguments: [albumId])
			for (trackId, position, data) in trackRows {
				try db.execute(
					sql: "INSERT OR REPLACE INTO offline_album_track (album_id, track_id, position, payload) VALUES (?, ?, ?, ?)",
					arguments: [albumId, trackId, position, data]
				)
			}
		}
	}
	
	func removeAlbum(id: Int) async throws {
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM offline_album WHERE album_id = ?", arguments: [id])
		}
	}
	
	@MainActor
	func addPlaylist(_ playlist: Playlist) async throws {
		let data = try JSONEncoder().encode(playlist)
		let playlistId = playlist.id
		let now = Date().timeIntervalSince1970
		try await dbPool.write { db in
			try db.execute(
				sql: "INSERT OR IGNORE INTO offline_playlist (playlist_uuid, payload, added_at) VALUES (?, ?, ?)",
				arguments: [playlistId, data, now]
			)
		}
	}
	
	@MainActor
	func replacePlaylistItems(playlistId: String, items: [PlaylistItem]) async throws {
		let encoder = JSONEncoder()
		let rows: [(Int, Int, String, Data)] = items.enumerated().compactMap { index, item in
			guard let data = try? encoder.encode(item) else { return nil }
			let kind = item.video != nil ? "video" : "track"
			return (index, item.mediaId, kind, data)
		}
		try await dbPool.write { db in
			let exists = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM offline_playlist WHERE playlist_uuid = ?)", arguments: [playlistId]) ?? false
			guard exists else { return }
			try db.execute(sql: "DELETE FROM offline_playlist_item WHERE playlist_uuid = ?", arguments: [playlistId])
			for (position, mediaId, kind, data) in rows {
				try db.execute(
					sql: "INSERT INTO offline_playlist_item (playlist_uuid, position, media_id, kind, payload) VALUES (?, ?, ?, ?, ?)",
					arguments: [playlistId, position, mediaId, kind, data]
				)
			}
		}
	}
	
	func removePlaylist(id: String) async throws {
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM offline_playlist WHERE playlist_uuid = ?", arguments: [id])
		}
	}
	
	@MainActor
	func addVideo(_ video: Video) async throws {
		let data = try JSONEncoder().encode(video)
		let videoId = video.id
		let now = Date().timeIntervalSince1970
		try await dbPool.write { db in
			try db.execute(
				sql: "INSERT OR IGNORE INTO offline_video (video_id, payload, added_at) VALUES (?, ?, ?)",
				arguments: [videoId, data, now]
			)
		}
	}
	
	func removeVideo(id: Int) async throws {
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM offline_video WHERE video_id = ?", arguments: [id])
		}
	}
	
	func clearAllGoalState() async throws {
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM offline_favorite_track")
			try db.execute(sql: "DELETE FROM offline_album")
			try db.execute(sql: "DELETE FROM offline_playlist")
			try db.execute(sql: "DELETE FROM offline_video")
		}
	}
	
	// MARK: - Concrete Downloaded File Records
	
	func fetchDownloadedTracks() async throws -> [Int: DownloadedTrackRecord] {
		try await dbPool.read { db in
			let rows = try Row.fetchAll(db, sql: "SELECT track_id, variant, file_name, downloaded_at FROM downloaded_track")
			var result: [Int: DownloadedTrackRecord] = [:]
			for row in rows {
				let record = DownloadedTrackRecord(
					trackId: row["track_id"],
					variant: row["variant"],
					fileName: row["file_name"],
					downloadedAt: row["downloaded_at"]
				)
				result[record.trackId] = record
			}
			return result
		}
	}
	
	func fetchDownloadedTrack(id: Int) async throws -> DownloadedTrackRecord? {
		try await dbPool.read { db in
			guard let row = try Row.fetchOne(db, sql: "SELECT track_id, variant, file_name, downloaded_at FROM downloaded_track WHERE track_id = ?", arguments: [id]) else {
				return nil
			}
			return DownloadedTrackRecord(
				trackId: row["track_id"],
				variant: row["variant"],
				fileName: row["file_name"],
				downloadedAt: row["downloaded_at"]
			)
		}
	}
	
	func upsertDownloadedTrack(trackId: Int, variant: String, fileName: String) async throws {
		let now = Date().timeIntervalSince1970
		try await dbPool.write { db in
			try db.execute(
				sql: "INSERT OR REPLACE INTO downloaded_track (track_id, variant, file_name, downloaded_at) VALUES (?, ?, ?, ?)",
				arguments: [trackId, variant, fileName, now]
			)
		}
	}
	
	func removeDownloadedTracks(ids: [Int]) async throws {
		guard !ids.isEmpty else { return }
		try await dbPool.write { db in
			let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
			try db.execute(sql: "DELETE FROM downloaded_track WHERE track_id IN (\(placeholders))", arguments: StatementArguments(ids))
		}
	}
	
	func replaceAllDownloadedTracks(_ records: [DownloadedTrackRecord]) async throws {
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM downloaded_track")
			for record in records {
				try db.execute(
					sql: "INSERT INTO downloaded_track (track_id, variant, file_name, downloaded_at) VALUES (?, ?, ?, ?)",
					arguments: [record.trackId, record.variant, record.fileName, record.downloadedAt]
				)
			}
		}
	}
	
	func fetchDownloadedVideos() async throws -> [Int: DownloadedVideoRecord] {
		try await dbPool.read { db in
			let rows = try Row.fetchAll(db, sql: "SELECT video_id, file_name, downloaded_at FROM downloaded_video")
			var result: [Int: DownloadedVideoRecord] = [:]
			for row in rows {
				let record = DownloadedVideoRecord(
					videoId: row["video_id"],
					fileName: row["file_name"],
					downloadedAt: row["downloaded_at"]
				)
				result[record.videoId] = record
			}
			return result
		}
	}
	
	func fetchDownloadedVideo(id: Int) async throws -> DownloadedVideoRecord? {
		try await dbPool.read { db in
			guard let row = try Row.fetchOne(db, sql: "SELECT video_id, file_name, downloaded_at FROM downloaded_video WHERE video_id = ?", arguments: [id]) else {
				return nil
			}
			return DownloadedVideoRecord(
				videoId: row["video_id"],
				fileName: row["file_name"],
				downloadedAt: row["downloaded_at"]
			)
		}
	}
	
	func upsertDownloadedVideo(videoId: Int, fileName: String) async throws {
		let now = Date().timeIntervalSince1970
		try await dbPool.write { db in
			try db.execute(
				sql: "INSERT OR REPLACE INTO downloaded_video (video_id, file_name, downloaded_at) VALUES (?, ?, ?)",
				arguments: [videoId, fileName, now]
			)
		}
	}
	
	func removeDownloadedVideos(ids: [Int]) async throws {
		guard !ids.isEmpty else { return }
		try await dbPool.write { db in
			let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
			try db.execute(sql: "DELETE FROM downloaded_video WHERE video_id IN (\(placeholders))", arguments: StatementArguments(ids))
		}
	}
	
	func replaceAllDownloadedVideos(_ records: [DownloadedVideoRecord]) async throws {
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM downloaded_video")
			for record in records {
				try db.execute(
					sql: "INSERT INTO downloaded_video (video_id, file_name, downloaded_at) VALUES (?, ?, ?)",
					arguments: [record.videoId, record.fileName, record.downloadedAt]
				)
			}
		}
	}
}
