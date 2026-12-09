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
	
	case favoriteArtists = "Favorite Artists"
	case favoriteAlbums = "Favorite Albums"
	case favoritePlaylists = "Favorite Playlists"
	case favoriteTracks = "Favorite Tracks"
	case favoriteVideos = "Favorite Videos"
	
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
		case .favoriteArtists: "Artists"
		case .favoriteAlbums: "Albums"
		case .favoritePlaylists: "Playlists"
		case .favoriteTracks: "Tracks"
		case .favoriteVideos: "Videos"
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
		String(describing: playlist?.uuid) +
		String(describing: folder?.id) +
		String(describing: mix?.id) +
		String(describing: track?.id)
	}
	
	var viewType: ViewType
	var artist: Artist?
	var album: Album?
	var playlist: Playlist?
	var folder: PlaylistFolder?
	var mix: MixesItem?
	var track: Track?
	
	var loadingState: LoadingState = .loading
	var isNowPlaying: Bool = false
	
	enum CodingKeys: String, CodingKey {
		case viewType, artist, album, playlist, folder, mix, track, loadingState
		case searchResponse, mixes, artists, albums, albumsEpsAndSingles, albumsAppearances
		case playlists, tracks, videos, playlistItems, folderItems
	}
	
	var searchResponse: SearchResponse?
	var mixes: [MixesItem]?
	var artists: [Artist]?
	var albums: [Album]?
	var albumsEpsAndSingles: [Album]?	// Artist EPS & Singles
	var albumsAppearances: [Album]?		// Artist Appearances
	var playlists: [Playlist]?
	var tracks: [Track]?
	var videos: [Video]?
	/// Of a playlist, in their order, while `tracks` has only its tracks
	var playlistItems: [PlaylistItem]?
	/// The favorite playlists with their folders. Nil if they couldn't be loaded, then `playlists` has them without folders.
	var folderItems: [PlaylistFolderItem]?
	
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
	
	func isBase() -> Bool {
		viewType == .newReleases || viewType == .myMixes ||
			viewType == .favoriteArtists || viewType == .favoriteAlbums ||
			viewType == .favoritePlaylists || viewType == .favoriteTracks ||
			viewType == .favoriteVideos
	}
}

struct ColumnScrollRequest: Equatable {
	/// The view's ID of the column to scroll to, nil for the first column
	let columnID: String?
	let token = UUID()
}

@Observable
final class ViewState {
	let session: Session
	let offline: Offline
	/// Plays videos opened by a link
	@ObservationIgnored let player: Player
	@ObservationIgnored var cache: ViewCache
	/// Loads the favorites into the local library, whose observation then shows them
	@ObservationIgnored weak var favoritesState: FavoritesState?
	
	var searchTerm: String = ""
	var collectionFilterText: String = ""
	var newReleasesIncludeEps: Bool = false
	var stack: [TidalSwiftView] = [] { didSet { hasUnsavedChanges = true } }
	var savedBrowseStack: [TidalSwiftView]? = nil
	var scrollRequest: ColumnScrollRequest? = nil
	var history: [TidalSwiftView] = []
	@ObservationIgnored var maxHistoryItems: Int = 100
	
	@ObservationIgnored var refreshTask: Task<Void, Never>?
	/// The navigation whose new columns are loading, which a later one replaces
	@ObservationIgnored private var pendingNavigation: UUID?
	@ObservationIgnored var lastSearchTerm: String = ""
	
	@ObservationIgnored var hasUnsavedChanges = false
	
	#if canImport(AppKit)
	/// The main window showing this view state, so other windows can bring it forward
	@ObservationIgnored weak var window: NSWindow?
	#endif
	
	init(session: Session, offline: Offline, player: Player, cache: ViewCache) {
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
	
	/// - Parameter columnID: The column it's pushed from, whose later columns go
	func push(view: TidalSwiftView, fromColumn columnID: String? = nil) {
		refreshTask?.cancel()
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
		case artist(id: Int, artist: Artist? = nil)
		case album(id: Int, album: Album? = nil)
		case playlist(uuid: String, playlist: Playlist? = nil)
		case mix(MixesItem)
		case track(Track, isNowPlaying: Bool = false)
		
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
			case .playlist(let uuid, _):
				return view.viewType == .playlist && view.playlist?.uuid == uuid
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
	}
	
	/// Tail-matches, replaces by tier, or inserts/appends a sequence of hierarchy targets in one pass,
	/// loads any newly placed nodes, and scrolls to the first target matching `scrollTo` (or the last target if nil).
	/// When `from` is set and all targets have a higher-level (smaller) tier than the source column
	/// (leaf -> higher-level navigation), intermediate pages are inserted/replaced without resetting from Tier 1.
	func navigate(
		to targets: [NavigationTarget],
		openFirstTrackAsNowPlaying: Bool = false,
		from sourceColumnID: String? = nil,
		scrollTo: ((NavigationTarget) -> Bool)? = nil
	) {
		guard !targets.isEmpty else { return }
		refreshTask?.cancel()
		// Positions only count within this one change of the stack
		let sourceColumn = index(ofColumn: sourceColumnID)
		
		var effectiveTargets = targets
		if openFirstTrackAsNowPlaying,
		   let lastTarget = targets.last,
		   lastTarget.tier < 3,
		   let firstTrack = stack.last(where: { lastTarget.matches($0) })?.tracks?.first {
			effectiveTargets.append(.track(firstTrack, isNowPlaying: true))
		}
		
		let isLeafToHigherLevel: Bool = {
			guard let sourceColumn, stack.indices.contains(sourceColumn) else { return false }
			let sourceTier = stack[sourceColumn].viewType.tier
			return effectiveTargets.allSatisfy { $0.tier < sourceTier }
		}()
		let minTier = effectiveTargets.map(\.tier).min() ?? 1
		let maxTier = effectiveTargets.map(\.tier).max() ?? 3
		let sourceTier = sourceColumn.flatMap { stack.indices.contains($0) ? stack[$0].viewType.tier : nil }
		// Worked out on a copy, which replaces the stack at once when the new columns have loaded,
		// so the columns shown stay in their slots until then instead of emptying them in between
		var newStack = stack
		if !isLeafToHigherLevel {
			if minTier <= 2 {
				let hasAnyMatch = effectiveTargets.contains { target in
					if newStack.contains(where: { target.matches($0) }) { return true }
					if case .album(_, let album) = target,
					   let artistIds = album?.artists?.map(\.id),
					   newStack.contains(where: { $0.viewType == .artist && ($0.artist.map { artistIds.contains($0.id) } ?? false) }) {
						return true
					}
					return false
				}
				if !hasAnyMatch, newStack.contains(where: { $0.viewType.tier >= 1 }) {
					if sourceTier == nil || minTier <= sourceTier! {
						savedBrowseStack = stack
					}
					newStack.removeAll { $0.viewType.tier >= 1 }
				}
			}
			if !openFirstTrackAsNowPlaying, newStack.contains(where: { $0.viewType.tier > maxTier }) {
				newStack.removeAll { $0.viewType.tier > maxTier }
			}
		}
		
		var scrollIndex: Int?
		/// The columns placed new, which load together
		var newNodes: [PlacedNode] = []
		
		for (index, target) in effectiveTargets.enumerated() {
			let shouldOpenFirstTrack = openFirstTrackAsNowPlaying && index == effectiveTargets.count - 1 && target.tier < 3
			
			let placedIndex: Int
			if let existingIndex = newStack.lastIndex(where: { target.matches($0) }) {
				if case .track(_, let isNowPlaying) = target, isNowPlaying {
					newStack[existingIndex].isNowPlaying = true
				}
				placedIndex = existingIndex
			} else {
				let newView = target.makeView()
				if let replaceIndex = newStack.lastIndex(where: { $0.viewType.tier == target.tier }) {
					if !isLeafToHigherLevel, sourceTier == nil || target.tier <= sourceTier! {
						savedBrowseStack = stack
					}
					newStack[replaceIndex] = newView
					placedIndex = replaceIndex
				} else {
					let insertIndex = newStack.firstIndex(where: { $0.viewType.tier > target.tier }) ?? newStack.count
					newStack.insert(newView, at: insertIndex)
					placedIndex = insertIndex
				}
				
				if newView.viewType != .search && newView.viewType != .track {
					addToHistory(newView)
				}
				newNodes.append(PlacedNode(target: target, opensFirstTrack: shouldOpenFirstTrack))
			}
			
			if let scrollTo {
				if scrollIndex == nil && scrollTo(target) {
					scrollIndex = placedIndex
				}
			} else {
				scrollIndex = placedIndex
			}
		}
		
		if newNodes.isEmpty {
			pendingNavigation = nil
			stack = newStack
			if let scrollIndex {
				scrollRequest = ColumnScrollRequest(columnID: newStack[scrollIndex].id)
			}
		} else {
			loadNodes(newNodes, into: newStack, scrollingTo: scrollIndex)
		}
	}
	
	/// Keeps the song info column's "Now Playing" mode in step with the player.
	///
	/// A Now Playing column follows the current track. A browsing column that shows the current track,
	/// for example after its Play button or a single click on the playing row, becomes a Now Playing one.
	/// Browsing columns of other tracks are left untouched.
	func syncNowPlaying(with currentTrack: Track?) {
		guard let currentTrack, let idx = stack.lastIndex(where: { $0.viewType == .track }) else {
			return
		}
		let view = stack[idx]
		if view.track == currentTrack {
			if !view.isNowPlaying {
				stack[idx].isNowPlaying = true
			}
		} else if view.isNowPlaying {
			var trackView = TidalSwiftView(viewType: .track, track: currentTrack)
			trackView.loadingState = .successful
			trackView.isNowPlaying = true
			stack[idx] = trackView
		}
	}
	
	/// A column's loaded content, written to it once all columns of the navigation have loaded
	private struct LoadedNode {
		let matches: (TidalSwiftView) -> Bool
		let apply: (inout TidalSwiftView) -> Void
	}
	
	/// A column a navigation placed new
	private struct PlacedNode {
		let target: NavigationTarget
		let opensFirstTrack: Bool
	}
	
	/// The columns one navigation opens, while they load
	private final class NodeBatch {
		let nodes: [PlacedNode]
		var loaded: [LoadedNode?]
		
		init(_ nodes: [PlacedNode]) {
			self.nodes = nodes
			self.loaded = Array(repeating: nil, count: nodes.count)
		}
	}
	
	/// Loads the columns together and shows them at once, so they don't appear one by one as each finishes
	/// Loads the new columns together, then shows the navigation's stack at once with them,
	/// so they don't appear one by one and the columns shown before keep their slots meanwhile.
	/// - Parameters:
	///   - newStack: The stack the navigation worked out, with the new columns not loaded yet
	///   - scrollIndex: In `newStack`, the column to scroll to once it's shown
	private func loadNodes(_ nodes: [PlacedNode], into newStack: [TidalSwiftView], scrollingTo scrollIndex: Int?) {
		let batch = NodeBatch(nodes)
		let navigation = UUID()
		pendingNavigation = navigation
		let shownColumnIDs = stack.map(\.id)
		Task {
			// Each loads in its own task, all at the same time, and the columns show once the last one is done
			let loads = batch.nodes.indices.map { index in
				Task {
					batch.loaded[index] = await loadedNode(for: batch.nodes[index].target)
				}
			}
			for load in loads {
				await load.value
			}
			// Another navigation, or other columns chosen meanwhile, replaced this one
			guard pendingNavigation == navigation, stack.map(\.id) == shownColumnIDs else { return }
			pendingNavigation = nil
			
			var updatedStack = newStack
			var newColumnIDs: Set<String> = []
			var firstTrackToOpen: (track: Track, columnID: String)?
			for (node, loadedNode) in zip(batch.nodes, batch.loaded) {
				guard let loadedNode, let index = updatedStack.lastIndex(where: loadedNode.matches) else { continue }
				loadedNode.apply(&updatedStack[index])
				newColumnIDs.insert(updatedStack[index].id)
				if node.opensFirstTrack, let firstTrack = updatedStack[index].tracks?.first {
					firstTrackToOpen = (firstTrack, updatedStack[index].id)
				}
			}
			// The columns kept from before may have loaded meanwhile
			let currentColumns = Dictionary(stack.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
			for index in updatedStack.indices where !newColumnIDs.contains(updatedStack[index].id) {
				if var current = currentColumns[updatedStack[index].id] {
					current.isNowPlaying = updatedStack[index].isNowPlaying
					updatedStack[index] = current
				}
			}
			
			stack = updatedStack
			if let scrollIndex, updatedStack.indices.contains(scrollIndex) {
				scrollRequest = ColumnScrollRequest(columnID: updatedStack[scrollIndex].id)
			}
			for node in nodes {
				// Shown below the rest, so it fills in once the column is there
				if case .artist(let artistId, _) = node.target {
					Task {
						await loadArtistDetails(artistId: artistId)
					}
				}
			}
			if let firstTrackToOpen {
				navigate(to: [.track(firstTrackToOpen.track, isNowPlaying: true)], from: firstTrackToOpen.columnID)
			}
		}
	}
	
	private func loadedNode(for target: NavigationTarget) async -> LoadedNode? {
		switch target {
		case .artist(let artistId, let artist):
			async let artistData = session.artist(artistId: artistId)
			async let topTracks = session.artistTopTracks(artistId: artistId)
			async let albums = session.artistAlbums(artistId: artistId)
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
			async let albumData = needsAlbumFetch ? session.album(albumId: albumId) : nil
			async let tracks = session.albumTracks(albumId: albumId)
			let loaded = await (albumData, tracks)
			return LoadedNode(
				matches: { $0.viewType == .album && ($0.album?.id == albumId || $0.album == nil) },
				apply: { view in
					view.album = loaded.0 ?? album
					view.tracks = loaded.1
					view.loadingState = loaded.1 != nil ? .successful : .error
				}
			)
		case .playlist(let playlistUuid, let playlist):
			let needsPlaylistFetch = playlist == nil
			async let fetchedPlaylist = needsPlaylistFetch ? session.playlist(playlistId: playlistUuid) : nil
			async let items = session.playlistItems(playlistId: playlistUuid)
			let resolvedPlaylist = await fetchedPlaylist ?? playlist
			let resolvedItems = await items
			return LoadedNode(
				matches: { $0.viewType == .playlist && ($0.playlist?.uuid == playlistUuid || $0.playlist == nil) },
				apply: { view in
					view.playlist = resolvedPlaylist
					view.setPlaylistItems(resolvedItems)
					view.loadingState = resolvedItems != nil ? .successful : .error
				}
			)
		case .mix(let mix):
			let tracks = await session.mixPlaylistTracks(mixId: mix.id)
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
	private func loadArtistDetails(artistId: Int) async {
		async let eps = session.artistAlbums(artistId: artistId, filter: .epsAndSingles)
		async let appearances = session.artistAlbums(artistId: artistId, filter: .appearances)
		async let videos = session.artistVideos(artistId: artistId)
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
		refreshTask?.cancel()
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
		refreshTask?.cancel()
		stack.removeLast(stack.count - columnIndex)
	}
	
	func removeColumn(_ columnID: String?) {
		guard stack.count > 1, let index = index(ofColumn: columnID) else { return }
		refreshTask?.cancel()
		stack.remove(at: index)
	}
	
	/// Goes back to a folder of the favorite playlists, or to the root for nil, if it's on the stack, and opens it otherwise
	func show(folder: PlaylistFolder?) {
		let index = stack.lastIndex { view in
			if let folder {
				view.viewType == .playlistFolder && view.folder?.id == folder.id
			} else {
				view.viewType == .favoritePlaylists
			}
		}
		if let index {
			refreshTask?.cancel()
			stack.removeLast(stack.count - 1 - index)
			refreshCurrentView()
		} else if let folder {
			push(view: TidalSwiftView(viewType: .playlistFolder, folder: folder))
		} else {
			push(view: TidalSwiftView(viewType: .favoritePlaylists))
		}
	}
	
	func pop() {
		guard stack.count > 1 else { return }
		stack.removeLast()
		refreshCurrentView()
	}
	
	func clearStack() {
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
