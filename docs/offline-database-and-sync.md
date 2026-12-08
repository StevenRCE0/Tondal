# Offline Database & Sync Architecture

Design plan for replacing the `UserDefaults` JSON blobs and `MainActor`-bound sync loop in `Offline.swift` with GRDB (SQLite) and a dedicated background sync engine.

## Goals

- Eliminate main-thread blocking from JSON encoding, `UserDefaults` writes, and directory scans.
- Replace uncoordinated `Task`s and boolean flags (`syncRunning`, `syncAgain`) with a single coalescing sync state machine.
- Keep all heavy database, network, and filesystem work off `@MainActor`, while giving SwiftUI views fast, synchronous, reactive state.
- Support macOS, iOS, and visionOS cleanly.

## 1. Persistence Layer (GRDB / SQLite)

- **Dependency:** Add [GRDB.swift](https://github.com/groue/GRDB.swift) via Swift Package Manager.
- **Database location:** `<Application Support>/TidalSwift/offline.sqlite` using `DatabasePool` (WAL mode) for concurrent reads and serialized background writes.
- **Backup exclusion:** Mark `offline.sqlite` (and the offline media directory) with `isExcludedFromBackup = true` since all data is derived from Tidal and re-downloadable.
- **Migration:** Start fresh. Ignore legacy `OfflineDB:*` keys in `UserDefaults.standard` (optionally remove them on first launch). No JSON-to-SQLite migration.

## 2. Schema (Concrete State Only)

The database stores only **concrete** state: the user's offline goal state and the files actually present on disk. Intermediate/in-progress download states are intentionally omitted for now and can be added in a separate table later if needed.

### Goal State Tables
- `offline_favorite_track` (`track_id` PK, `position`, `payload` JSON/Data)
- `offline_album` (`album_id` PK, `payload` JSON/Data, `added_at`)
- `offline_album_track` (`album_id`, `track_id`, `position`, `payload` JSON/Data, PK `(album_id, track_id)`, FK `album_id` -> `offline_album` `ON DELETE CASCADE`)
- `offline_playlist` (`playlist_uuid` PK, `payload` JSON/Data, `added_at`)
- `offline_playlist_item` (`playlist_uuid`, `position`, `media_id`, `kind`, `payload` JSON/Data, PK `(playlist_uuid, position)`, FK `playlist_uuid` -> `offline_playlist` `ON DELETE CASCADE`)
- `offline_video` (`video_id` PK, `payload` JSON/Data, `added_at`)

### Concrete File Tables
- `downloaded_track` (`track_id` PK, `variant` TEXT — `"atmos"` or `AudioQuality.rawValue`, `file_name` TEXT, `downloaded_at`)
- `downloaded_video` (`video_id` PK, `file_name` TEXT, `downloaded_at`)

Tracking concrete downloaded files in SQLite avoids `FileManager.contentsOfDirectory` scans on the hot path; disk reconciliation only needs to run at startup or explicit repair to prune orphaned rows/files.

## 3. UI Observation (`@Observable` + `ValueObservation`)

- `Offline` remains `@MainActor` `@Observable` in the SwiftUI environment, holding lightweight in-memory `Set` caches populated by GRDB `ValueObservation` (on `DatabasePool`):
  - `offlineAlbumIds: Set<Int>`
  - `offlinePlaylistIds: Set<String>`
  - `offlineVideoIds: Set<Int>`
  - `goalTrackIds: Set<Int>`
  - `downloadedTrackIds: Set<Int>`
- SwiftUI views (`isAlbumOffline`, `isPlaylistOffline`, `isTrackOffline`, `isVideoOffline`, etc.) stay synchronous and `O(1)`.
- When SQLite commits a change, `ValueObservation` delivers the updated IDs to `@MainActor`, automatically updating SwiftUI views without calling `viewState.refreshCurrentView()` on every track.

## 4. Sync Engine (`actor OfflineSyncEngine`)

- **Isolation:** Dedicated `actor` (never `@MainActor`) owning `DatabasePool`, `Session`, and `DownloadStatus`.
- **Coalescing state machine:** Replace `syncRunning`/`syncAgain` flags with an explicit state (`idle`, `running`, `needsResync`) so rapid mutations (e.g., toggling settings, adding/removing multiple items, `removeAll()`) coalesce cleanly and support structured cancellation.
- **Two-phase sync:**
  1. **Metadata sync:** Refresh favorite tracks and offline playlists from Tidal API, writing diffs to SQLite in a single transaction per collection.
  2. **Media sync:** Diff goal tracks/videos against `downloaded_track`/`downloaded_video` and `wantedVariant(of:)`:
     - Delete removed/stale files off the main thread and remove their `downloaded_*` rows.
     - Download missing/outdated tracks using a `TaskGroup` with **bounded concurrency (max 3 concurrent track downloads)**, per-item error isolation, and exponential backoff on rate limits or transient network errors.
     - Commit each completed download to `downloaded_track` / `downloaded_video` immediately so progress is durable across app restarts.
     - Download videos sequentially or with low concurrency via `HLSDownloader`.

## 5. Rollout Steps

1. Add `GRDB` package dependency to `TidalSwift.xcodeproj`.
2. Create `OfflineDatabase.swift` (schema, `DatabaseMigrator`, read/write queries, `ValueObservation` setup).
3. Create `OfflineSyncEngine.swift` (coalescing sync actor, bounded `TaskGroup` downloader, startup disk reconciliation).
4. Update `Offline.swift` to act as the thin `@MainActor` `@Observable` facade over `OfflineDatabase` and `OfflineSyncEngine`.
5. Verify builds for macOS, iOS Simulator, and visionOS Simulator.
