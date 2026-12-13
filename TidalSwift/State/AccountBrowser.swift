import Foundation
import Observation
import OSLog
import TidalSwiftLib

private let logger = Logger(category: "AccountBrowser")

/// The state of an account's main windows, the same for every provider whose service has a library.
/// The account's windows share its library, sorting and downloads; each has its own columns and dialogs, a ``BrowserWindow``.
/// Tidal's model adds its session and downloads, which the windows then offer too.
@Observable
final class AccountBrowser {
	let accountID: StreamingAccount.ID
	let service: any StreamingService
	let streaming: StreamingServiceRegistry
	/// Only for Tidal accounts
	let session: Session?
	/// Only for Tidal accounts
	let offline: Offline?
	let library: LibraryState
	let sortingState = SortingState()
	@ObservationIgnored private let storage: () -> AccountStorage
	@ObservationIgnored let player: Player

	/// The account's open windows, by their ID
	private(set) var windows: [UUID: BrowserWindow] = [:]
	/// The window of the account the user acted in last, which the menus and the player act on
	private(set) var activeWindowID: UUID?

	@ObservationIgnored private var isActive = false
	@ObservationIgnored private var saveTask: Task<Void, Never>?
	/// The cache a new window starts with, the account's
	@ObservationIgnored private var cache = ViewCache()

	init(
		accountID: StreamingAccount.ID,
		service: any StreamingService,
		streaming: StreamingServiceRegistry,
		session: Session? = nil,
		offline: Offline? = nil,
		player: Player,
		storage: @escaping () -> AccountStorage
	) {
		self.accountID = accountID
		self.service = service
		self.streaming = streaming
		self.session = session
		self.offline = offline
		self.player = player
		self.storage = storage
		let database: () async -> OfflineDatabase?
		if let offline {
			database = { await offline.libraryDatabase() }
		} else {
			let url = storage().offlineDatabaseURL
			database = {
				do {
					try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
					return try await OfflineDatabase.open(at: url)
				} catch {
					logger.error("Couldn't open the library database: \(error.localizedDescription, privacy: .public)")
					return nil
				}
			}
		}
		library = LibraryState(service: service, streaming: streaming, offline: offline, accountID: accountID, database: database)
		library.viewStates = { [weak self] in
			self?.windows.values.map(\.viewState) ?? []
		}
	}

	var playbackContext: PlaybackContext {
		PlaybackContext(accountID: accountID, session: session, streaming: streaming, offline: offline)
	}

	func supports(_ capabilities: StreamingCapabilities) -> Bool {
		service.supports(capabilities)
	}

	/// An image's URL at least `size` pixels wide, as the service resolves it
	func artworkURL(_ artwork: MediaArtwork?, size: Int) -> URL? {
		artwork.flatMap { service.artworkURL(for: $0, size: size) }
	}

	/// Whether items can be added to playlists, which needs editable playlists
	var canEditPlaylists: Bool {
		service.supports(.playlistEditing)
	}

	var activeWindow: BrowserWindow? {
		activeWindowID.flatMap { windows[$0] } ?? windows.values.first
	}

	/// The columns of the window the user acted in last
	var viewState: ViewState? {
		activeWindow?.viewState
	}

	var allViewStates: [ViewState] {
		windows.values.map(\.viewState)
	}

	// MARK: - Lifecycle

	/// Loads what the account's windows share and starts saving changes, once
	func activate() {
		guard !isActive else { return }
		isActive = true
		restoreSortingState()
		if let data = StateStore.data(for: .viewCache, in: storage()),
		   let cache = try? JSONDecoder().decode(ViewCache.self, from: data) {
			self.cache = cache
			for window in windows.values {
				window.viewState.cache = cache
			}
		}
		startSaveLoop()
		Task {
			try? await Task.sleep(for: .seconds(1))
			library.refresh()
		}
	}

	func deactivate() {
		saveTask?.cancel()
		closeModals()
	}

	func becameActive() {
		guard isActive else { return }
		library.refresh()
	}

	func syncLibrary() {
		library.sync()
	}

	func closeModals() {
		for window in windows.values {
			window.closeModals()
		}
	}

	// MARK: - Windows

	/// The state of one of the account's windows, restored the first time it's asked for
	func window(_ id: UUID) -> BrowserWindow {
		if let window = windows[id] {
			return window
		}
		let viewState = ViewState(service: service, session: session, offline: offline, player: player, cache: cache)
		viewState.library = library
		let window = BrowserWindow(id: id, viewState: viewState)
		windows[id] = window
		if activeWindowID == nil {
			activeWindowID = id
		}
		restoreViewState(of: window)
		if viewState.stack.isEmpty {
			viewState.push(view: TidalSwiftView(viewType: .libraryAlbums))
		} else {
			viewState.refreshCurrentView()
		}
		return window
	}

	func windowBecameActive(_ id: UUID) {
		if windows[id] != nil, activeWindowID != id {
			activeWindowID = id
		}
	}

	/// - Parameter keepsState: Whether the window opens again with its columns, as when the app quits with it open
	func closeWindow(_ id: UUID, keepsState: Bool) {
		guard let window = windows.removeValue(forKey: id) else { return }
		let storage = storage()
		if keepsState {
			saveViewState(of: window, async: false)
		} else {
			StateStore.set(nil, for: .viewStateStack, in: storage, window: id)
			StateStore.set(nil, for: .viewStateHistory, in: storage, window: id)
		}
		cache = window.viewState.cache
		saveViewCache(async: false)
		if activeWindowID == id {
			activeWindowID = windows.keys.first
		}
	}

	// MARK: - State

	private func restoreSortingState() {
		let storage = storage()
		guard let data = UserDefaults.standard.data(forKey: storage.defaultsKey("SortingState")),
			  let codableSS = try? JSONDecoder().decode(CodableSortingState.self, from: data) else {
			return
		}
		sortingState.libraryPlaylistSorting = codableSS.libraryPlaylistSorting
		sortingState.libraryPlaylistReversed = codableSS.libraryPlaylistReversed
		sortingState.libraryAlbumSorting = codableSS.libraryAlbumSorting
		sortingState.libraryAlbumReversed = codableSS.libraryAlbumReversed
		sortingState.libraryTrackSorting = codableSS.libraryTrackSorting
		sortingState.libraryTrackReversed = codableSS.libraryTrackReversed
		sortingState.libraryVideoSorting = codableSS.libraryVideoSorting
		sortingState.libraryVideoReversed = codableSS.libraryVideoReversed
		sortingState.libraryArtistSorting = codableSS.libraryArtistSorting
		sortingState.libraryArtistReversed = codableSS.libraryArtistReversed
		sortingState.offlinePlaylistSorting = codableSS.offlinePlaylistSorting
		sortingState.offlinePlaylistReversed = codableSS.offlinePlaylistReversed
		sortingState.offlineAlbumSorting = codableSS.offlineAlbumSorting
		sortingState.offlineAlbumReversed = codableSS.offlineAlbumReversed
		sortingState.offlineTrackSorting = codableSS.offlineTrackSorting
		sortingState.offlineTrackReversed = codableSS.offlineTrackReversed
		sortingState.offlineVideoSorting = codableSS.offlineVideoSorting ?? .dateAdded
		sortingState.offlineVideoReversed = codableSS.offlineVideoReversed ?? false
		sortingState.libraryPlaylistShowsFolders = codableSS.libraryPlaylistShowsFolders ?? true
	}

	/// A window's columns and history. The first window of an account that has none of its own takes the account's, which versions before windows had their own saved.
	private func restoreViewState(of window: BrowserWindow) {
		let storage = storage()
		let viewState = window.viewState
		var stackData = StateStore.data(for: .viewStateStack, in: storage, window: window.id)
		var historyData = StateStore.data(for: .viewStateHistory, in: storage, window: window.id)
		if stackData == nil, historyData == nil {
			stackData = StateStore.data(for: .viewStateStack, in: storage)
			historyData = StateStore.data(for: .viewStateHistory, in: storage)
			if stackData != nil || historyData != nil {
				StateStore.set(nil, for: .viewStateStack, in: storage)
				StateStore.set(nil, for: .viewStateHistory, in: storage)
			}
		}
		if let stackData,
		   let stack = try? JSONDecoder().decode([TidalSwiftView].self, from: stackData),
		   stack.first?.viewType != .search {
			viewState.stack = stack
		}
		if let historyData, let history = try? JSONDecoder().decode([TidalSwiftView].self, from: historyData) {
			viewState.history = history
		}
		if storage.isLegacy {
			UserDefaults.standard.removeObject(forKey: "SearchTerm")
		}
		viewState.newReleasesIncludeEps = UserDefaults.standard.bool(forKey: storage.defaultsKey("NewReleasesIncludeEps"))
		let maxHistoryItems = UserDefaults.standard.integer(forKey: storage.defaultsKey("ViewStateHistoryMaxItems"))
		viewState.maxHistoryItems = maxHistoryItems != 0 ? maxHistoryItems : 100
		viewState.hasUnsavedChanges = false
	}

	private func saveViewState(of window: BrowserWindow, async: Bool = true) {
		let storage = storage()
		let viewState = window.viewState
		UserDefaults.standard.set(viewState.newReleasesIncludeEps, forKey: storage.defaultsKey("NewReleasesIncludeEps"))
		UserDefaults.standard.set(viewState.maxHistoryItems, forKey: storage.defaultsKey("ViewStateHistoryMaxItems"))
		let stackSnapshot = viewState.stack.first?.viewType == .search ? nil : viewState.stack
		let historySnapshot = viewState.history
		let id = window.id
		let write: @Sendable () -> Void = {
			if let stackSnapshot {
				StateStore.set(try? JSONEncoder().encode(stackSnapshot), for: .viewStateStack, in: storage, window: id)
			}
			StateStore.set(try? JSONEncoder().encode(historySnapshot), for: .viewStateHistory, in: storage, window: id)
		}
		if async {
			Task.detached(priority: .utility, operation: write)
		} else {
			write()
		}
	}

	private func saveSortingState() {
		let codableSS = CodableSortingState(
			libraryPlaylistSorting: sortingState.libraryPlaylistSorting,
			libraryPlaylistReversed: sortingState.libraryPlaylistReversed,
			libraryAlbumSorting: sortingState.libraryAlbumSorting,
			libraryAlbumReversed: sortingState.libraryAlbumReversed,
			libraryTrackSorting: sortingState.libraryTrackSorting,
			libraryTrackReversed: sortingState.libraryTrackReversed,
			libraryVideoSorting: sortingState.libraryVideoSorting,
			libraryVideoReversed: sortingState.libraryVideoReversed,
			libraryArtistSorting: sortingState.libraryArtistSorting,
			libraryArtistReversed: sortingState.libraryArtistReversed,
			offlinePlaylistSorting: sortingState.offlinePlaylistSorting,
			offlinePlaylistReversed: sortingState.offlinePlaylistReversed,
			offlineAlbumSorting: sortingState.offlineAlbumSorting,
			offlineAlbumReversed: sortingState.offlineAlbumReversed,
			offlineTrackSorting: sortingState.offlineTrackSorting,
			offlineTrackReversed: sortingState.offlineTrackReversed,
			offlineVideoSorting: sortingState.offlineVideoSorting,
			offlineVideoReversed: sortingState.offlineVideoReversed,
			libraryPlaylistShowsFolders: sortingState.libraryPlaylistShowsFolders
		)
		UserDefaults.standard.set(try? JSONEncoder().encode(codableSS), forKey: storage().defaultsKey("SortingState"))
	}

	/// The active window's cache, which is the most current
	private func saveViewCache(async: Bool = true) {
		let storage = storage()
		let cacheSnapshot = activeWindow?.viewState.cache ?? cache
		let write: @Sendable () -> Void = {
			StateStore.set(try? JSONEncoder().encode(cacheSnapshot), for: .viewCache, in: storage)
		}
		if async {
			Task.detached(priority: .utility, operation: write)
		} else {
			write()
		}
	}

	func saveState() {
		guard isActive else { return }
		for window in windows.values {
			saveViewState(of: window, async: false)
		}
		saveViewCache(async: false)
		saveSortingState()
	}

	private func startSaveLoop() {
		saveTask = Task { [weak self] in
			while !Task.isCancelled {
				do {
					try await Task.sleep(for: .seconds(10))
				} catch {
					return
				}
				self?.saveUnsavedChanges()
			}
		}
	}

	private func saveUnsavedChanges() {
		for window in windows.values where window.viewState.hasUnsavedChanges {
			window.viewState.hasUnsavedChanges = false
			saveViewState(of: window)
		}
		if sortingState.hasUnsavedChanges {
			sortingState.hasUnsavedChanges = false
			saveSortingState()
		}
	}

	// MARK: - Current Track

	/// Whether the player plays for this account
	var ownsPlayer: Bool {
		player.ownerAccountID == accountID
	}

	var hasCurrentTrack: Bool {
		ownsPlayer && !player.queueInfo.queue.isEmpty
	}

	private var currentTrack: MediaTrack? {
		guard hasCurrentTrack else { return nil }
		return player.queueInfo.currentItem
	}

	var trackIsInLibrary: Bool {
		currentTrack.map { library.contains($0.id) } ?? false
	}

	var albumIsInLibrary: Bool {
		currentTrack?.album.map { library.contains($0.id) } ?? false
	}

	func goToAlbum() {
		guard let album = currentTrack?.album else { return }
		viewState?.navigate(to: [.album(album)])
	}

	func goToArtist() {
		guard let artist = currentTrack?.artists.first else { return }
		viewState?.navigate(to: [.artist(artist)])
	}

	func addCurrentTrackToLibrary() {
		guard let track = currentTrack else { return }
		library.add(track: track)
	}

	func removeCurrentTrackFromLibrary() {
		guard let track = currentTrack else { return }
		library.remove(track: track)
	}

	func addCurrentTrackToPlaylist() {
		guard let track = currentTrack else { return }
		activeWindow?.playlistEditingValues.addToPlaylist(tracks: [track])
	}

	func addCurrentAlbumToLibrary() {
		guard let album = currentTrack?.album else { return }
		library.add(album: album, isPartial: true)
	}

	func removeCurrentAlbumFromLibrary() {
		guard let album = currentTrack?.album else { return }
		library.remove(album: album)
	}

	func addQueueToPlaylist() {
		guard ownsPlayer else { return }
		activeWindow?.playlistEditingValues.addToPlaylist(tracks: player.queueInfo.queue)
	}

	func playAlbum(id: MediaID) {
		Task {
			guard let album = try? await service.album(id) else {
				logger.error("Couldn't load album \(id, privacy: .public) to play")
				return
			}
			player.claim(for: playbackContext)
			player.add(album: album, .now)
			viewState?.navigate(to: [.album(album)], openFirstTrackAsNowPlaying: true)
		}
	}
}
