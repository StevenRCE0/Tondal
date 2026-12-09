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
	@Entry var columnIndex: Int? = nil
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
	let index: Int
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
	
	func view(at columnIndex: Int?) -> TidalSwiftView? {
		if let columnIndex, stack.indices.contains(columnIndex) {
			return stack[columnIndex]
		}
		return stack.last
	}
	
	func push(view: TidalSwiftView, fromColumn columnIndex: Int? = nil) {
		refreshTask?.cancel()
		if let columnIndex, columnIndex < stack.count {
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
		from sourceColumn: Int? = nil,
		scrollTo: ((NavigationTarget) -> Bool)? = nil
	) {
		guard !targets.isEmpty else { return }
		refreshTask?.cancel()
		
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
		if !isLeafToHigherLevel {
			if minTier <= 2 {
				let hasAnyMatch = effectiveTargets.contains { target in
					if stack.contains(where: { target.matches($0) }) { return true }
					if case .album(_, let album) = target,
					   let artistIds = album?.artists?.map(\.id),
					   stack.contains(where: { $0.viewType == .artist && ($0.artist.map { artistIds.contains($0.id) } ?? false) }) {
						return true
					}
					return false
				}
				if !hasAnyMatch, stack.contains(where: { $0.viewType.tier >= 1 }) {
					if sourceTier == nil || minTier <= sourceTier! {
						savedBrowseStack = stack
					}
					stack.removeAll { $0.viewType.tier >= 1 }
				}
			}
			if !openFirstTrackAsNowPlaying, stack.contains(where: { $0.viewType.tier > maxTier }) {
				stack.removeAll { $0.viewType.tier > maxTier }
			}
		}
		
		var scrollIndex: Int?
		
		for (index, target) in effectiveTargets.enumerated() {
			let shouldOpenFirstTrack = openFirstTrackAsNowPlaying && index == effectiveTargets.count - 1 && target.tier < 3
			
			let placedIndex: Int
			if let existingIndex = stack.lastIndex(where: { target.matches($0) }) {
				if case .track(_, let isNowPlaying) = target, isNowPlaying {
					stack[existingIndex].isNowPlaying = true
				}
				placedIndex = existingIndex
			} else {
				let newView = target.makeView()
				if let replaceIndex = stack.lastIndex(where: { $0.viewType.tier == target.tier }) {
					if !isLeafToHigherLevel, sourceTier == nil || target.tier <= sourceTier! {
						savedBrowseStack = stack
					}
					stack[replaceIndex] = newView
					placedIndex = replaceIndex
				} else {
					let insertIndex = stack.firstIndex(where: { $0.viewType.tier > target.tier }) ?? stack.count
					stack.insert(newView, at: insertIndex)
					placedIndex = insertIndex
				}
				
				if newView.viewType != .search && newView.viewType != .track {
					addToHistory(newView)
				}
				loadNode(target, openFirstTrackAsNowPlaying: shouldOpenFirstTrack)
			}
			
			if let scrollTo {
				if scrollIndex == nil && scrollTo(target) {
					scrollIndex = placedIndex
				}
			} else {
				scrollIndex = placedIndex
			}
		}
		
		if let scrollIndex {
			scrollRequest = ColumnScrollRequest(index: scrollIndex)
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
	
	private func loadNode(_ target: NavigationTarget, openFirstTrackAsNowPlaying: Bool = false) {
		switch target {
		case .artist(let artistId, let artist):
			Task {
				async let artistData = session.artist(artistId: artistId)
				async let topTracks = session.artistTopTracks(artistId: artistId)
				async let albums = session.artistAlbums(artistId: artistId)
				async let eps = session.artistAlbums(artistId: artistId, filter: .epsAndSingles)
				async let appearances = session.artistAlbums(artistId: artistId, filter: .appearances)
				async let videos = session.artistVideos(artistId: artistId)
				let primary = await (artistData, topTracks, albums)
				guard !Task.isCancelled else { return }
				if let idx = stack.lastIndex(where: { $0.viewType == .artist && ($0.artist?.id == artistId || $0.artist == nil) }) {
					var updated = stack[idx]
					updated.artist = primary.0 ?? artist
					updated.tracks = primary.1
					updated.albums = primary.2
					updated.loadingState = (primary.0 ?? artist) != nil ? .successful : .error
					stack[idx] = updated
					if openFirstTrackAsNowPlaying, let firstTrack = updated.tracks?.first {
						navigate(to: [.track(firstTrack, isNowPlaying: true)], from: idx)
					}
				}
				let secondary = await (eps, appearances, videos)
				guard !Task.isCancelled else { return }
				if let idx = stack.lastIndex(where: { $0.viewType == .artist && ($0.artist?.id == artistId || $0.artist == nil) }) {
					var updated = stack[idx]
					updated.albumsEpsAndSingles = secondary.0
					updated.albumsAppearances = secondary.1
					updated.videos = secondary.2
					stack[idx] = updated
				}
			}
		case .album(let albumId, let album):
			let needsAlbumFetch = album?.releaseDate == nil
			Task {
				async let albumData = needsAlbumFetch ? session.album(albumId: albumId) : nil
				async let tracks = session.albumTracks(albumId: albumId)
				let loaded = await (albumData, tracks)
				guard !Task.isCancelled else { return }
				if let idx = stack.lastIndex(where: { $0.viewType == .album && ($0.album?.id == albumId || $0.album == nil) }) {
					var updated = stack[idx]
					updated.album = loaded.0 ?? album
					updated.tracks = loaded.1
					updated.loadingState = loaded.1 != nil ? .successful : .error
					stack[idx] = updated
					if openFirstTrackAsNowPlaying, let firstTrack = updated.tracks?.first {
						navigate(to: [.track(firstTrack, isNowPlaying: true)], from: idx)
					}
				}
			}
		case .playlist(let playlistUuid, let playlist):
			let needsPlaylistFetch = playlist == nil
			Task {
				async let fetchedPlaylist = needsPlaylistFetch ? session.playlist(playlistId: playlistUuid) : nil
				async let items = session.playlistItems(playlistId: playlistUuid)
				let resolvedPlaylist = await fetchedPlaylist ?? playlist
				let resolvedItems = await items
				guard !Task.isCancelled else { return }
				if let idx = stack.lastIndex(where: { $0.viewType == .playlist && ($0.playlist?.uuid == playlistUuid || $0.playlist == nil) }) {
					var updated = stack[idx]
					updated.playlist = resolvedPlaylist
					updated.setPlaylistItems(resolvedItems)
					updated.loadingState = resolvedItems != nil ? .successful : .error
					stack[idx] = updated
					if openFirstTrackAsNowPlaying, let firstTrack = updated.tracks?.first {
						navigate(to: [.track(firstTrack, isNowPlaying: true)], from: idx)
					}
				}
			}
		case .mix(let mix):
			Task {
				let tracks = await session.mixPlaylistTracks(mixId: mix.id)
				guard !Task.isCancelled else { return }
				if let idx = stack.lastIndex(where: { $0.viewType == .mix && $0.mix?.id == mix.id }) {
					var updated = stack[idx]
					updated.tracks = tracks
					updated.loadingState = tracks != nil ? .successful : .error
					stack[idx] = updated
					if openFirstTrackAsNowPlaying, let firstTrack = updated.tracks?.first {
						navigate(to: [.track(firstTrack, isNowPlaying: true)], from: idx)
					}
				}
			}
		case .track:
			break
		}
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
			scrollRequest = ColumnScrollRequest(index: saved.count - 1)
		}
		if stack.last?.loadingState != .successful {
			refreshCurrentView()
		}
	}
	
	func pop(toColumn columnIndex: Int) {
		guard columnIndex >= 0, columnIndex < stack.count else { return }
		refreshTask?.cancel()
		stack.removeLast(stack.count - 1 - columnIndex)
	}
	
	func removeColumn(at index: Int) {
		guard stack.count > 1, stack.indices.contains(index) else { return }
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
