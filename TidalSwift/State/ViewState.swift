//
//  ViewState.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 16.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "ViewState")

enum ViewType: String, Codable {
	case search = "Search"
	
	case newReleases = "New Releases"
	case myMixes = "My Mixes"
	
	case libraryArtists = "Favorite Artists"
	case libraryAlbums = "Favorite Albums"
	case libraryPlaylists = "Favorite Playlists"
	case libraryTracks = "Favorite Tracks"
	case libraryVideos = "Favorite Videos"
	
	case artist = "Artist"
	case album = "Album"
	case playlist = "Playlist"
	case playlistFolder = "Playlist Folder"
	case mix = "Mix"
	case track = "Track"
	
	/// Hierarchy tier: [search result/collection] (0) - [artist] (1) - [album/playlist] (2) - [song/video] (3)
	var tier: Int {
		switch self {
		case .artist:
			return 1
		case .album, .playlist, .mix:
			return 2
		case .track:
			return 3
		default:
			return 0
		}
	}
	
	/// The name shown for the view. The raw value stays as it was, as saved stacks are decoded with it.
	var title: String {
		switch self {
		case .libraryArtists: "Artists"
		case .libraryAlbums: "Albums"
		case .libraryPlaylists: "Playlists"
		case .libraryTracks: "Tracks"
		case .libraryVideos: "Videos"
		default: rawValue
		}
	}
}

extension EnvironmentValues {
	/// The ID of the view a column shows, which finds it in the stack while other columns come and go
	@Entry var columnID: String? = nil
	/// For the space the window's title bar controls take
	@Entry var isFirstColumn = false
}

struct TidalSwiftView: Codable, Equatable, Identifiable {
	var id: String { viewType.rawValue +
		String(describing: artist?.id) +
		String(describing: album?.id) +
		String(describing: playlist?.id) +
		String(describing: folder?.id) +
		String(describing: mix?.id) +
		String(describing: track?.id)
	}
	
	var viewType: ViewType
	var artist: MediaArtist?
	var album: MediaAlbum?
	var playlist: MediaPlaylist?
	/// Only Tidal has playlist folders
	var folder: PlaylistFolder?
	var mix: MediaMix?
	var track: MediaTrack?
	
	var loadingState: LoadingState = .loading
	var isNowPlaying: Bool = false
	
	enum CodingKeys: String, CodingKey {
		case viewType, artist, album, playlist, folder, mix, track, loadingState
		case searchResponse, mixes, artists, albums, albumsEpsAndSingles, albumsAppearances
		case playlists, tracks, videos, playlistItems, folderItems
	}
	
	var searchResponse: MediaSearchResults?
	var mixes: [MediaMix]?
	var artists: [MediaArtist]?
	var albums: [MediaAlbum]?
	var albumsEpsAndSingles: [MediaAlbum]?	// Artist EPS & Singles
	var albumsAppearances: [MediaAlbum]?		// Artist Appearances
	var playlists: [MediaPlaylist]?
	var tracks: [MediaTrack]?
	var videos: [MediaVideo]?
	/// Of a playlist, in their order, while `tracks` has only its tracks
	var playlistItems: [MediaPlaylistEntry]?
	/// The library's playlists with their folders. Nil if they couldn't be loaded, then `playlists` has them without folders.
	var folderItems: [LibraryPlaylistItem]?
	
	static func == (lhs: TidalSwiftView, rhs: TidalSwiftView) -> Bool {
		lhs.viewType == rhs.viewType && lhs.artist == rhs.artist &&
			lhs.album == rhs.album && lhs.playlist == rhs.playlist &&
			lhs.folder == rhs.folder && lhs.folderItems == rhs.folderItems &&
			lhs.mix == rhs.mix && lhs.track == rhs.track && lhs.loadingState == rhs.loadingState &&
			lhs.isNowPlaying == rhs.isNowPlaying &&
			lhs.searchResponse == rhs.searchResponse && lhs.mixes == rhs.mixes &&
			lhs.artists == rhs.artists && lhs.albums == rhs.albums &&
			lhs.playlists == rhs.playlists && lhs.tracks == rhs.tracks &&
			lhs.videos == rhs.videos && lhs.playlistItems == rhs.playlistItems
	}
	
	fileprivate static func equateBase(_ lhs: TidalSwiftView, _ rhs: TidalSwiftView) -> Bool {
		lhs.viewType == rhs.viewType && lhs.artist == rhs.artist &&
			lhs.album == rhs.album && lhs.playlist == rhs.playlist &&
			lhs.folder?.id == rhs.folder?.id && lhs.mix == rhs.mix &&
			lhs.track == rhs.track
	}
	
	var displayTitle: String {
		album?.title ?? artist?.name ?? playlist?.title ?? folder?.name ?? mix?.title ?? track?.title ?? viewType.title
	}
}

struct ColumnScrollRequest: Equatable {
	/// The view's ID of the column to scroll to, nil for the first column
	let columnID: String?
	/// Without, the columns stay where they are, as for a column opened in place by the arrow keys
	var scrolls = true
	let token = UUID()
}

@Observable
final class ViewState {
	/// The account's service, which loads every column
	let service: any StreamingService
	/// Tidal's own session, for what only Tidal has, like playlist folders. Nil for other providers.
	let session: Session?
	/// Tidal's downloads. Nil for other providers.
	let offline: Offline?
	/// Plays videos opened by a link
	@ObservationIgnored let player: Player
	@ObservationIgnored var cache: ViewCache
	/// Loads the library into the database, whose observation then shows them
	@ObservationIgnored weak var library: LibraryState?
	
	var searchTerm: String = ""
	var collectionFilterText: String = ""
	var newReleasesIncludeEps: Bool = false
	var stack: [TidalSwiftView] = [] {
		didSet {
			hasUnsavedChanges = true
			cancelRefreshesOfClosedColumns()
		}
	}
	var savedBrowseStack: [TidalSwiftView]? = nil
	var scrollRequest: ColumnScrollRequest? = nil
	var history: [TidalSwiftView] = []
	@ObservationIgnored var maxHistoryItems: Int = 100
	
	/// The columns refreshing in the background, by their view's ID
	@ObservationIgnored private var refreshTasks: [String: Task<Void, Never>] = [:]
	/// The navigation whose new columns are loading, which a later one replaces,
	/// as does a change of the columns by the user. Columns updating themselves, as when they load or follow the player, don't.
	@ObservationIgnored private var pendingNavigation: UUID?
	
	@ObservationIgnored var hasUnsavedChanges = false
	
	/// Loads running anywhere in the app, which the player bar shows
	private(set) var activeLoads = 0
	
	var isLoading: Bool {
		activeLoads > 0
	}
	
	func loading<T>(_ work: () async -> T) async -> T {
		activeLoads += 1
		defer { activeLoads -= 1 }
		return await work()
	}
	
	#if canImport(AppKit)
	/// The main window showing this view state, so other windows can bring it forward
	@ObservationIgnored weak var window: NSWindow?
	#endif
	
	init(service: any StreamingService, session: Session?, offline: Offline?, player: Player, cache: ViewCache) {
		self.service = service
		self.session = session
		self.offline = offline
		self.player = player
		self.cache = cache
	}
	
	/// The view a column shows, by its ID, so a column keeps its view while others are inserted or removed around it.
	/// Without an ID, the last one. Nil once the column is gone.
	func view(id columnID: String?) -> TidalSwiftView? {
		guard let columnID else { return stack.last }
		return stack.last { $0.id == columnID }
	}
	
	/// Where a column is in the stack, by its view's ID
	func index(ofColumn columnID: String?) -> Int? {
		guard let columnID else { return nil }
		return stack.lastIndex { $0.id == columnID }
	}
	
	/// Before the user changes the columns, which the navigation still loading no longer fits.
	/// The columns' own refreshes go on, unless the change closes them.
	private func cancelPendingNavigation() {
		pendingNavigation = nil
	}
	
	/// Refreshes a column in the background. Another refresh of it replaces this one, and closing it cancels it,
	/// so its loading state is never left behind by a change of the other columns.
	func startRefresh(of columnID: String, _ operation: @escaping @MainActor () async -> Void) {
		refreshTasks[columnID]?.cancel()
		refreshTasks[columnID] = Task {
			await loading(operation)
		}
	}
	
	private func cancelRefreshesOfClosedColumns() {
		guard !refreshTasks.isEmpty else { return }
		let columnIDs = Set(stack.map(\.id))
		for columnID in refreshTasks.keys where !columnIDs.contains(columnID) {
			refreshTasks.removeValue(forKey: columnID)?.cancel()
		}
	}
	
	/// - Parameter columnID: The column it's pushed from, whose later columns go
	func push(view: TidalSwiftView, fromColumn columnID: String? = nil) {
		cancelPendingNavigation()
		if let columnIndex = index(ofColumn: columnID) {
			stack.removeLast(stack.count - 1 - columnIndex)
		} else if view.viewType == .track, stack.last?.viewType == .track {
			stack.removeLast()
		}
		stack.append(view)
		if view.viewType != .search && view.viewType != .track {
			addToHistory(view)
		}
		refreshCurrentView()
	}
	
	enum NavigationTarget {
		case artist(id: MediaID, artist: MediaArtist? = nil)
		case album(id: MediaID, album: MediaAlbum? = nil)
		case playlist(id: MediaID, playlist: MediaPlaylist? = nil)
		case mix(MediaMix)
		case track(MediaTrack, isNowPlaying: Bool = false)
		
		static func artist(_ artist: MediaArtist) -> NavigationTarget {
			.artist(id: artist.id, artist: artist)
		}
		
		static func album(_ album: MediaAlbum) -> NavigationTarget {
			.album(id: album.id, album: album)
		}
		
		static func playlist(_ playlist: MediaPlaylist) -> NavigationTarget {
			.playlist(id: playlist.id, playlist: playlist)
		}
		
		var tier: Int {
			switch self {
			case .artist: return 1
			case .album, .playlist, .mix: return 2
			case .track: return 3
			}
		}
		
		func matches(_ view: TidalSwiftView) -> Bool {
			switch self {
			case .artist(let id, _):
				return view.viewType == .artist && view.artist?.id == id
			case .album(let id, _):
				return view.viewType == .album && view.album?.id == id
			case .playlist(let id, _):
				return view.viewType == .playlist && view.playlist?.id == id
			case .mix(let mix):
				return view.viewType == .mix && view.mix?.id == mix.id
			case .track(let track, _):
				return view.viewType == .track && view.track == track
			}
		}
		
		func makeView() -> TidalSwiftView {
			switch self {
			case .artist(_, let artist):
				return TidalSwiftView(viewType: .artist, artist: artist)
			case .album(_, let album):
				return TidalSwiftView(viewType: .album, album: album)
			case .playlist(_, let playlist):
				return TidalSwiftView(viewType: .playlist, playlist: playlist)
			case .mix(let mix):
				return TidalSwiftView(viewType: .mix, mix: mix)
			case .track(let track, let isNowPlaying):
				var view = TidalSwiftView(viewType: .track, track: track)
				view.loadingState = .successful
				view.isNowPlaying = isNowPlaying
				return view
			}
		}
		
		/// Whether the stack shows it, or for an album one of its artists, so the navigation continues from the columns shown
		func isRelated(to stack: [TidalSwiftView]) -> Bool {
			if stack.contains(where: matches) {
				return true
			}
			if case .album(_, let album) = self, let artistIds = album?.artists.map(\.id), !artistIds.isEmpty {
				return stack.contains { $0.viewType == .artist && $0.artist.map { artistIds.contains($0.id) } == true }
			}
			return false
		}
	}
	
	/// Opens a sequence of hierarchy targets in one pass and scrolls to the last.
	///
	/// Each target goes to the column already showing it, replaces the column of its tier,
	/// or is inserted before the first column of a lower level. Unless a target relates to the columns shown,
	/// the columns from tier 1 on are closed first, and so are the ones below the deepest target.
	/// When all targets have a higher level (smaller tier) than the source column (leaf -> higher-level navigation),
	/// nothing is closed, and the targets are inserted or replaced in the path to it.
	/// The columns placed new load together, and the stack changes once they have.
	/// - Parameters:
	///   - openFirstTrackAsNowPlaying: Also opens the last target's first track as playing
	///   - scrollsToTarget: Without, the columns stay where they are, as when the arrow keys open the next item in place
	func navigate(
		to targets: [NavigationTarget],
		openFirstTrackAsNowPlaying: Bool = false,
		from sourceColumnID: String? = nil,
		scrollsToTarget: Bool = true
	) {
		guard let lastTarget = targets.last else { return }
		
		var targets = targets
		// The first track is known once the last target has loaded, unless it's shown already
		var opensFirstTrackAfterLoading = false
		if openFirstTrackAsNowPlaying, lastTarget.tier < 3 {
			if let firstTrack = stack.last(where: lastTarget.matches)?.tracks?.first {
				targets.append(.track(firstTrack, isNowPlaying: true))
			} else {
				opensFirstTrackAfterLoading = true
			}
		}
		
		let sourceTier = index(ofColumn: sourceColumnID).map { stack[$0].viewType.tier }
		let isLeafToHigherLevel = sourceTier.map { sourceTier in targets.allSatisfy { $0.tier < sourceTier } } ?? false
		/// Whether closing or replacing the columns from this tier on can be undone with Snap Back
		let snapsBack = { (tier: Int) in !isLeafToHigherLevel && sourceTier.map { tier <= $0 } ?? true }
		var savesBrowseStack = false
		// Worked out on a copy, which replaces the stack at once when the new columns have loaded,
		// so the columns shown stay in their slots until then instead of emptying them in between
		var newStack = stack
		if !isLeafToHigherLevel {
			let minTier = targets.map(\.tier).min() ?? 1
			let maxTier = targets.map(\.tier).max() ?? 3
			if minTier <= 2,
			   !targets.contains(where: { $0.isRelated(to: newStack) }),
			   newStack.contains(where: { $0.viewType.tier >= 1 }) {
				savesBrowseStack = snapsBack(minTier)
				newStack.removeAll { $0.viewType.tier >= 1 }
			}
			// The first track opened after loading replaces the track column instead
			if !openFirstTrackAsNowPlaying {
				newStack.removeAll { $0.viewType.tier > maxTier }
			}
		}
		
		var targetIndex = 0
		var newNodes: [PlacedNode] = []
		var placedColumnIDs: Set<String> = []
		for (index, target) in targets.enumerated() {
			if let existingIndex = newStack.lastIndex(where: target.matches) {
				if case .track(_, let isNowPlaying) = target, isNowPlaying {
					newStack[existingIndex].isNowPlaying = true
				}
				targetIndex = existingIndex
				continue
			}
			let view = target.makeView()
			let placement = Self.place(view, in: &newStack)
			placedColumnIDs.insert(view.id)
			if placement.replaced, snapsBack(target.tier) {
				savesBrowseStack = true
			}
			if view.viewType != .track {
				addToHistory(view)
			}
			// A track's column is ready once placed
			if target.tier < 3 {
				newNodes.append(PlacedNode(
					target: target,
					opensFirstTrack: opensFirstTrackAfterLoading && index == targets.count - 1
				))
			}
			targetIndex = placement.index
		}
		
		let scrollRequest = ScrollTarget(index: targetIndex, scrolls: scrollsToTarget)
		if newNodes.isEmpty {
			show(newStack, scrollingTo: scrollRequest, savingBrowseStack: savesBrowseStack)
		} else {
			load(
				newNodes,
				into: newStack,
				placing: placedColumnIDs,
				scrollingTo: scrollRequest,
				savingBrowseStack: savesBrowseStack
			)
		}
	}
	
	/// Puts a new column in its tier's place: instead of the column of the same tier, or before the first of a lower level
	/// - Returns: Where it is, and whether it replaced a column
	private static func place(_ view: TidalSwiftView, in stack: inout [TidalSwiftView]) -> (index: Int, replaced: Bool) {
		let tier = view.viewType.tier
		if let index = stack.lastIndex(where: { $0.viewType.tier == tier }) {
			stack[index] = view
			return (index, true)
		}
		let index = stack.firstIndex { $0.viewType.tier > tier } ?? stack.count
		stack.insert(view, at: index)
		return (index, false)
	}
	
	/// Shows the track as playing in its column, opening the column if needed
	/// - Returns: Where the column is
	private static func openAsNowPlaying(_ track: MediaTrack, in stack: inout [TidalSwiftView]) -> Int {
		let target = NavigationTarget.track(track, isNowPlaying: true)
		if let index = stack.lastIndex(where: target.matches) {
			stack[index].isNowPlaying = true
			return index
		}
		return place(target.makeView(), in: &stack).index
	}
	
	/// A navigation's target column
	private struct ScrollTarget {
		/// In the navigation's stack
		var index: Int
		/// Whether the columns scroll to it
		let scrolls: Bool
	}
	
	/// Replaces the stack with a navigation's, along with the request to scroll to its target,
	/// so the columns scroll once they're shown
	private func show(_ newStack: [TidalSwiftView], scrollingTo target: ScrollTarget, savingBrowseStack: Bool) {
		pendingNavigation = nil
		if savingBrowseStack {
			savedBrowseStack = stack
		}
		stack = newStack
		scrollRequest = ColumnScrollRequest(columnID: newStack[target.index].id, scrolls: target.scrolls)
	}
	
	/// Keeps the song info column's "Now Playing" mode in step with the player.
	///
	/// A Now Playing column follows the current track in place, without scrolling the columns to it.
	/// A browsing column that shows the current track,
	/// for example after its Play button or a single click on the playing row, becomes a Now Playing one.
	/// Browsing columns of other tracks are left untouched.
	/// - Parameter followsTrack: Whether a Now Playing column of another track switches to the current one.
	///   Not when the column itself changed: a navigation may have opened a track as playing that the player is still
	///   loading, and switching it back would also cancel the navigation's scroll to it. The player switching follows.
	func syncNowPlaying(with currentTrack: MediaTrack?, followsTrack: Bool = true) {
		guard let currentTrack, let idx = stack.lastIndex(where: { $0.viewType == .track }) else {
			return
		}
		let view = stack[idx]
		if view.track == currentTrack {
			if !view.isNowPlaying {
				stack[idx].isNowPlaying = true
			}
		} else if followsTrack, view.isNowPlaying {
			var trackView = TidalSwiftView(viewType: .track, track: currentTrack)
			trackView.loadingState = .successful
			trackView.isNowPlaying = true
			stack[idx] = trackView
			// Its ID changes with the track, which would scroll the columns to it as a new column
			scrollRequest = ColumnScrollRequest(columnID: trackView.id, scrolls: false)
		}
	}
	
	/// A column a navigation placed new, which loads before it's shown
	private struct PlacedNode {
		let target: NavigationTarget
		/// Opens its first track as playing once it has loaded
		let opensFirstTrack: Bool
	}
	
	/// A column's loaded content, written to it once all columns of the navigation have loaded
	private struct LoadedNode {
		let matches: (TidalSwiftView) -> Bool
		let apply: (inout TidalSwiftView) -> Void
	}
	
	/// The loaded content of a navigation's new columns, filled in by the tasks loading them
	private final class LoadedNodes {
		var nodes: [LoadedNode?]
		
		init(count: Int) {
			nodes = Array(repeating: nil, count: count)
		}
	}
	
	/// Loads the new columns together, then shows the navigation's stack at once with them,
	/// so they don't appear one by one and the columns shown before keep their slots meanwhile.
	/// - Parameters:
	///   - newStack: The stack the navigation worked out, with the new columns not loaded yet
	///   - placedColumnIDs: Of the columns the navigation placed in `newStack`
	///   - target: The column to scroll to, unless a first track opens
	private func load(
		_ nodes: [PlacedNode],
		into newStack: [TidalSwiftView],
		placing placedColumnIDs: Set<String>,
		scrollingTo target: ScrollTarget,
		savingBrowseStack: Bool
	) {
		let navigation = UUID()
		pendingNavigation = navigation
		Task {
			let loaded = LoadedNodes(count: nodes.count)
			// Each loads in its own task, all at the same time
			let loads = nodes.indices.map { index in
				Task {
					loaded.nodes[index] = await loadedNode(for: nodes[index].target)
				}
			}
			await loading {
				for load in loads {
					await load.value
				}
			}
			// Another navigation, or other columns chosen meanwhile, replaced this one
			guard pendingNavigation == navigation else { return }
			
			var updatedStack = newStack
			var newColumnIDs = placedColumnIDs
			var firstTrack: MediaTrack?
			for (node, loadedNode) in zip(nodes, loaded.nodes) {
				guard let loadedNode, let index = updatedStack.lastIndex(where: loadedNode.matches) else { continue }
				loadedNode.apply(&updatedStack[index])
				newColumnIDs.insert(updatedStack[index].id)
				if node.opensFirstTrack {
					firstTrack = updatedStack[index].tracks?.first
				}
			}
			// The columns kept from before may have loaded meanwhile,
			// and a Now Playing column may have followed the player to another track
			let currentColumns = Dictionary(stack.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
			let nowPlayingColumn = stack.last { $0.viewType == .track && $0.isNowPlaying }
			for index in updatedStack.indices where !newColumnIDs.contains(updatedStack[index].id) {
				if var current = currentColumns[updatedStack[index].id] {
					current.isNowPlaying = updatedStack[index].isNowPlaying
					updatedStack[index] = current
				} else if updatedStack[index].viewType == .track, updatedStack[index].isNowPlaying, let nowPlayingColumn {
					updatedStack[index] = nowPlayingColumn
				}
			}
			// In the same change of the stack, so the columns scroll once, to it
			var target = target
			if let firstTrack {
				target.index = Self.openAsNowPlaying(firstTrack, in: &updatedStack)
			}
			
			show(updatedStack, scrollingTo: target, savingBrowseStack: savingBrowseStack)
			for node in nodes {
				// Shown below the rest, so it fills in once the column is there
				if case .artist(let artistId, _) = node.target {
					Task {
						await loading {
							await loadArtistDetails(artistId: artistId)
						}
					}
				}
			}
		}
	}
	
	private func loadedNode(for target: NavigationTarget) async -> LoadedNode? {
		let service = service
		switch target {
		case .artist(let artistId, let artist):
			async let artistData = try? service.artist(artistId)
			async let topTracks = try? service.artistTopTracks(artistId)
			async let albums = try? service.artistAlbums(artistId, filter: .albums)
			let loaded = await (artistData, topTracks, albums)
			return LoadedNode(
				matches: { $0.viewType == .artist && ($0.artist?.id == artistId || $0.artist == nil) },
				apply: { view in
					view.artist = loaded.0 ?? artist
					view.tracks = loaded.1
					view.albums = loaded.2
					view.loadingState = (loaded.0 ?? artist) != nil ? .successful : .error
				}
			)
		case .album(let albumId, let album):
			let needsAlbumFetch = album?.releaseDate == nil
			async let albumData = needsAlbumFetch ? try? service.album(albumId) : nil
			async let tracks = try? service.albumTracks(albumId)
			let loaded = await (albumData, tracks)
			var tracksOrOffline = loaded.1
			if tracksOrOffline == nil {
				tracksOrOffline = await offline?.getTracks(forAlbum: albumId)
			}
			let resolvedTracks = tracksOrOffline
			return LoadedNode(
				matches: { $0.viewType == .album && ($0.album?.id == albumId || $0.album == nil) },
				apply: { view in
					view.album = loaded.0 ?? album
					view.tracks = resolvedTracks
					view.loadingState = loaded.1 != nil ? .successful : .error
				}
			)
		case .playlist(let playlistId, let playlist):
			let needsPlaylistFetch = playlist == nil
			async let fetchedPlaylist = needsPlaylistFetch ? try? service.playlist(playlistId) : nil
			async let items = try? service.playlistItems(playlistId)
			let resolvedPlaylist = await fetchedPlaylist ?? playlist
			var resolvedItems = await items
			let loadedItems = resolvedItems != nil
			if resolvedItems == nil {
				resolvedItems = await offline?.getItems(forPlaylist: playlistId)
			}
			let shownItems = resolvedItems
			return LoadedNode(
				matches: { $0.viewType == .playlist && ($0.playlist?.id == playlistId || $0.playlist == nil) },
				apply: { view in
					view.playlist = resolvedPlaylist
					view.setPlaylistItems(shownItems)
					view.loadingState = loadedItems ? .successful : .error
				}
			)
		case .mix(let mix):
			let tracks = try? await service.mixTracks(mix.id)
			return LoadedNode(
				matches: { $0.viewType == .mix && $0.mix?.id == mix.id },
				apply: { view in
					view.tracks = tracks
					view.loadingState = tracks != nil ? .successful : .error
				}
			)
		case .track:
			// Ready once placed
			return nil
		}
	}
	
	/// The artist's EPs and singles, appearances and videos, which its column shows below the rest
	private func loadArtistDetails(artistId: MediaID) async {
		let service = service
		async let eps = try? service.artistAlbums(artistId, filter: .epsAndSingles)
		async let appearances = try? service.artistAlbums(artistId, filter: .appearances)
		async let videos = service.supports(.videos) ? try? service.artistVideos(artistId) : nil
		let loaded = await (eps, appearances, videos)
		guard !Task.isCancelled,
			  let index = stack.lastIndex(where: { $0.viewType == .artist && ($0.artist?.id == artistId || $0.artist == nil) })
		else { return }
		var updated = stack[index]
		updated.albumsEpsAndSingles = loaded.0
		updated.albumsAppearances = loaded.1
		updated.videos = loaded.2
		stack[index] = updated
	}
	
	var canSnapBack: Bool {
		savedBrowseStack != nil
	}
	
	var snapBackTitle: String {
		savedBrowseStack?.last?.track?.title
			?? savedBrowseStack?.last?.album?.title
			?? savedBrowseStack?.last?.playlist?.title
			?? savedBrowseStack?.last?.artist?.name
			?? savedBrowseStack?.last?.viewType.title
			?? "Previous"
	}
	
	func snapBack() {
		guard let saved = savedBrowseStack else { return }
		cancelPendingNavigation()
		stack = saved
		savedBrowseStack = nil
		if !saved.isEmpty {
			scrollRequest = ColumnScrollRequest(columnID: saved.last?.id)
		}
		if stack.last?.loadingState != .successful {
			refreshCurrentView()
		}
	}
	
	/// Goes back to the column before this one, closing it and the ones after it
	func pop(fromColumn columnID: String?) {
		guard let columnIndex = index(ofColumn: columnID), columnIndex > 0 else {
			pop()
			return
		}
		cancelPendingNavigation()
		stack.removeLast(stack.count - columnIndex)
	}
	
	func removeColumn(_ columnID: String?) {
		guard stack.count > 1, let index = index(ofColumn: columnID) else { return }
		cancelPendingNavigation()
		stack.remove(at: index)
	}
	
	/// Goes back to a folder of the library's playlists, or to the root for nil, if it's on the stack, and opens it otherwise
	func show(folder: PlaylistFolder?) {
		let index = stack.lastIndex { view in
			if let folder {
				view.viewType == .playlistFolder && view.folder?.id == folder.id
			} else {
				view.viewType == .libraryPlaylists
			}
		}
		if let index {
			cancelPendingNavigation()
			stack.removeLast(stack.count - 1 - index)
			refreshCurrentView()
		} else if let folder {
			push(view: TidalSwiftView(viewType: .playlistFolder, folder: folder))
		} else {
			push(view: TidalSwiftView(viewType: .libraryPlaylists))
		}
	}
	
	func pop() {
		guard stack.count > 1 else { return }
		cancelPendingNavigation()
		stack.removeLast()
		refreshCurrentView()
	}
	
	func clearStack() {
		cancelPendingNavigation()
		savedBrowseStack = nil
		stack.removeAll()
	}
	
	func addToHistory(_ view: TidalSwiftView) {
		// Ensure View only exists once in History
		history.removeAll(where: { TidalSwiftView.equateBase($0, view) })
		
		history.append(view)
		
		// Enforce Maximum
		if history.count > maxHistoryItems {
			history.removeFirst(history.count - maxHistoryItems)
		}
//		print("History count: \(history.count). Max items: \(maxHistoryItems)")
	}
	
	func clearHistory() {
		logger.debug("Clear History")
		history.removeAll()
		cache = ViewCache()
	}
	
	func clearEverything() {
		searchTerm = ""
		collectionFilterText = ""
		savedBrowseStack = nil
		clearStack()
		clearHistory()
	}
}
