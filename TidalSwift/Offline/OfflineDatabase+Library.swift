//
//  OfflineDatabase+Library.swift
//  TidalSwift
//

import Foundation
import GRDB
import OSLog

nonisolated private let logger = Logger(category: "OfflineDatabase+Library")

/// The kinds of favorites in the local library. Each has its own table, so observing one isn't woken by changes to the others.
nonisolated enum FavoriteKind: String, CaseIterable, Sendable {
	case track
	case album
	case artist
	case video
	case playlist
	
	var table: String { "library_\(rawValue)" }
}

/// A favorite in the local library
nonisolated struct FavoriteRow: Sendable, Equatable {
	/// Tidal's ID, as text for every kind
	let id: String
	/// When it became a favorite, in seconds since 1970
	let addedAt: Double
	/// The encoded item. Nil for one known only in part, like the album of a track, which counts but isn't listed.
	let payload: Data?
	
	init(id: String, addedAt: Date, payload: Data?) {
		self.id = id
		self.addedAt = addedAt.timeIntervalSince1970
		self.payload = payload
	}
	
	fileprivate init(row: Row) {
		id = row["id"]
		addedAt = row["added_at"]
		payload = row["payload"]
	}
}

/// The local library: the favorites, which `FavoritesState` is the only one to write, as the gate into it.
/// Loading from Tidal and editing write the rows, and their observation is what the app shows.
/// Which of them are downloaded is decided apart from this, by the offline goal state.
nonisolated extension OfflineDatabase {
	static func createLibraryTables(_ db: Database) throws {
		for kind in FavoriteKind.allCases {
			try db.create(table: kind.table) { t in
				t.primaryKey("id", .text)
				t.column("added_at", .double).notNull()
				t.column("payload", .blob)
			}
		}
	}
	
	/// The favorite tracks the offline library downloads are the library's, while they're saved offline.
	/// So the old copy of them moves into the library, and the switch into the database, where the snapshot observes it.
	static func moveFavoriteTracksIntoLibrary(_ db: Database) throws {
		try db.create(table: "offline_setting") { t in
			t.primaryKey("id", .integer)
			t.column("save_favorite_tracks", .boolean).notNull()
		}
		// Only filled while they were saved offline. The engine stores the actual switch at startup.
		let saved = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM offline_favorite_track)") ?? false
		try db.execute(sql: "INSERT INTO offline_setting (id, save_favorite_tracks) VALUES (1, ?)", arguments: [saved])
		// Kept in their order until the next load, so their files aren't deleted in the meantime
		try db.execute(sql: """
			INSERT OR IGNORE INTO library_track (id, added_at, payload)
			SELECT CAST(track_id AS TEXT), -position, payload FROM offline_favorite_track
			""")
		try db.execute(sql: "DROP TABLE offline_favorite_track")
	}
	
	/// SQL condition for whether the favorite tracks of the library are downloaded
	static let savesFavoriteTracks = "(SELECT save_favorite_tracks FROM offline_setting WHERE id = 1) = 1"
	
	/// Whether the favorite tracks of the library are downloaded
	func setSaveFavoriteTracks(_ enabled: Bool) async throws {
		try await dbPool.write { db in
			try db.execute(sql: "UPDATE offline_setting SET save_favorite_tracks = ? WHERE id = 1", arguments: [enabled])
		}
	}
	
	// MARK: - Library Observation
	
	/// The favorites of a kind, newest first
	func libraryObservation(of kind: FavoriteKind) -> ValueObservation<ValueReducers.Fetch<[FavoriteRow]>> {
		let sql = "SELECT id, added_at, payload FROM \(kind.table) ORDER BY added_at DESC"
		return ValueObservation.tracking { db in
			try Row.fetchAll(db, sql: sql).map(FavoriteRow.init(row:))
		}
	}
	
	// MARK: - Library Writes
	
	/// Replaces the favorites of a kind with the ones loaded from Tidal, then applies the edits Tidal may not have had then
	/// - Parameter edits: By ID, the row an edit put there, or nil for a removal
	func replaceLibrary(_ kind: FavoriteKind, with rows: [FavoriteRow], applying edits: [String: FavoriteRow?]) async throws {
		try await dbPool.write { db in
			try db.execute(sql: "DELETE FROM \(kind.table)")
			for row in rows {
				try Self.upsert(row, into: kind, db)
			}
			for (id, row) in edits {
				if let row {
					try Self.upsert(row, into: kind, db)
				} else {
					try db.execute(sql: "DELETE FROM \(kind.table) WHERE id = ?", arguments: [id])
				}
			}
		}
		logger.debug("Stored \(rows.count) favorite \(kind.rawValue, privacy: .public)s in the library")
	}
	
	/// Puts a favorite into the library, or takes it out for a nil row
	/// - Returns: The row there was before, to put back if Tidal refuses the change
	func setLibrary(_ kind: FavoriteKind, id: String, to row: FavoriteRow?) async throws -> FavoriteRow? {
		try await dbPool.write { db in
			let previous = try Row.fetchOne(
				db,
				sql: "SELECT id, added_at, payload FROM \(kind.table) WHERE id = ?",
				arguments: [id]
			).map(FavoriteRow.init(row:))
			if let row {
				try Self.upsert(row, into: kind, db)
			} else {
				try db.execute(sql: "DELETE FROM \(kind.table) WHERE id = ?", arguments: [id])
			}
			return previous
		}
	}
	
	/// After logging out
	func clearLibrary() async throws {
		try await dbPool.write { db in
			for kind in FavoriteKind.allCases {
				try db.execute(sql: "DELETE FROM \(kind.table)")
			}
		}
	}
	
	/// A favorite that's there already keeps when it was added, and its item unless the new row has one
	private static func upsert(_ row: FavoriteRow, into kind: FavoriteKind, _ db: Database) throws {
		try db.execute(
			sql: """
				INSERT INTO \(kind.table) (id, added_at, payload) VALUES (?, ?, ?)
				ON CONFLICT(id) DO UPDATE SET payload = COALESCE(excluded.payload, payload)
				""",
			arguments: [row.id, row.addedAt, row.payload]
		)
	}
}
