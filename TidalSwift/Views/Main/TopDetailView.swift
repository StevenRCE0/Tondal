//
//  MasterDetailView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 20.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog
#if canImport(AppKit)
import AppKit
#endif

private let logger = Logger(category: "TopDetailView")

struct TopDetailView: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(QueueInfo.self) private var queueInfo
	@State private var columnVisibility: NavigationSplitViewVisibility = .all
	#if canImport(AppKit)
	@State private var escapeMonitor: Any?
	@State private var window: NSWindow?
	/// In full screen the window buttons are gone, so the first header needn't make room for them
	@State private var isFullScreen = false
	/// Where the window buttons and the toolbar items next to them end while they lie over the first column,
	/// as measured once the title bar settled. Zero while the sidebar is shown.
	@State private var titlebarControlsEnd: CGFloat = 0
	@State private var titlebarMeasureTask: Task<Void, Never>?
	#endif
	
	init(session: Session, player: Player) {
		self.session = session
		self.player = player
	}
	
	var body: some View {
		let selectionBinding = Binding<ViewType?>(
			get: { viewState.stack.first?.viewType ?? viewState.stack.last?.viewType },
			set: { newValue in
				guard newValue != viewState.stack.first?.viewType else { return }
				Task {
					viewState.clearStack()
					if let viewType = newValue {
						viewState.push(view: TidalSwiftView(viewType: viewType))
					}
				}
			})
		return VStack(spacing: 0) {
			NavigationSplitView(columnVisibility: $columnVisibility) {
				TopView(selection: selectionBinding, session: session)
					.navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
			} detail: {
				DetailView(session: session, player: player)
					.environment(\.leadingTitlebarControlsEnd, leadingTitlebarControlsEnd)
					.frame(minWidth: 720, maxWidth: .infinity, maxHeight: .infinity)
					.background(detailBackground)
					#if os(macOS)
					// Up into the title bar. Its toolbar hides in full screen, so there too.
					.ignoresSafeArea(.container, edges: .top)
					#endif
			}
			#if os(macOS)
			.modifier(HiddenTitleToolbarModifier())
			#endif
			Divider()
			PlayerInfoView(session: session, player: player)
		}
		.frame(minHeight: 540)
		// Also on launch, where the restored song info column loses its mode
		.onChange(of: queueInfo.currentItem, initial: true) { _, newTrack in
			viewState.syncNowPlaying(with: newTrack)
		}
		.onChange(of: viewState.stack.last(where: { $0.viewType == .track })?.track) { _, _ in
			viewState.syncNowPlaying(with: queueInfo.currentItem)
		}
		#if canImport(AppKit)
		.background {
			WindowReader { newWindow in
				window = newWindow
			}
		}
		.onChange(of: columnVisibility) { _, _ in
			measureTitlebarControls()
		}
		.onChange(of: viewState.canSnapBack) { _, _ in
			measureTitlebarControls()
		}
		.onChange(of: isFullScreen) { _, _ in
			measureTitlebarControls()
		}
		// Resizing and full screen move or hide the title bar's controls
		.task(id: window.map(ObjectIdentifier.init)) {
			measureTitlebarControls()
			await remeasureTitlebarControls(on: NSWindow.didResizeNotification)
		}
		.task(id: window.map(ObjectIdentifier.init)) {
			await remeasureTitlebarControls(on: NSWindow.didEnterFullScreenNotification)
		}
		// Switched as the transition starts, so the headers move with it rather than after it
		.task(id: window.map(ObjectIdentifier.init)) {
			isFullScreen = window?.styleMask.contains(.fullScreen) ?? false
			await follow(NSWindow.willEnterFullScreenNotification, isFullScreen: true)
		}
		.task(id: window.map(ObjectIdentifier.init)) {
			await follow(NSWindow.willExitFullScreenNotification, isFullScreen: false)
		}
		.task(id: window.map(ObjectIdentifier.init)) {
			await remeasureTitlebarControls(on: NSWindow.didExitFullScreenNotification)
		}
		.onAppear {
			installEscapeMonitor()
		}
		.onDisappear {
			removeEscapeMonitor()
		}
		#else
		.onKeyPress(.escape) {
			guard viewState.stack.count > 1 else { return .ignored }
			viewState.pop()
			return .handled
		}
		#endif
	}
	
	/// Zero while the sidebar is shown, which the title bar's controls then lie over, so the header keeps its usual padding
	private var leadingTitlebarControlsEnd: CGFloat {
		#if canImport(AppKit)
		titlebarControlsEnd
		#else
		0
		#endif
	}
	
	#if canImport(AppKit)
	private func installEscapeMonitor() {
		guard escapeMonitor == nil else { return }
		escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
			guard event.keyCode == 53,
				  event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
				  event.window == viewState.window || (viewState.window == nil && event.window == NSApp.keyWindow),
				  event.window?.attachedSheet == nil,
				  viewState.stack.count > 1 else {
				return event
			}
			Task { @MainActor in
				viewState.pop()
			}
			return nil
		}
	}
	
	private func follow(_ name: Notification.Name, isFullScreen fullScreen: Bool) async {
		for await notification in NotificationCenter.default.notifications(named: name) {
			if (notification.object as? NSWindow) === window {
				isFullScreen = fullScreen
			}
		}
	}
	
	private func remeasureTitlebarControls(on name: Notification.Name) async {
		for await notification in NotificationCenter.default.notifications(named: name) {
			if (notification.object as? NSWindow) === window {
				measureTitlebarControls()
			}
		}
	}
	
	/// Waits for the sidebar and the toolbar items to stop moving, then moves the first header along in one animation
	private func measureTitlebarControls() {
		// In case SwiftUI replaced its window delegate since
		if let window {
			FullScreenWindowDelegate.install(on: window)
		}
		titlebarMeasureTask?.cancel()
		titlebarMeasureTask = Task {
			var lastEnd: CGFloat?
			// Settled once two measurements in a row agree, after at most a second
			for _ in 0..<10 {
				try? await Task.sleep(for: .milliseconds(100))
				guard !Task.isCancelled else { return }
				// In full screen the headers sit below the toolbar, so its controls aren't in their way
				let overlapsHeader = columnVisibility == .detailOnly && !isFullScreen
				let end = overlapsHeader ? (window?.leadingTitlebarControlsEnd ?? 0) : 0
				if let lastEnd, abs(end - lastEnd) < 0.5 {
					break
				}
				lastEnd = end
			}
			guard let end = lastEnd, abs(end - titlebarControlsEnd) >= 1 else { return }
			logger.info("Title bar controls end at \(end)")
			withAnimation(.easeInOut(duration: 0.25)) {
				titlebarControlsEnd = end
			}
		}
	}
	
	private func removeEscapeMonitor() {
		if let escapeMonitor {
			NSEvent.removeMonitor(escapeMonitor)
			self.escapeMonitor = nil
		}
	}
	#endif
	
	private var detailBackground: some ShapeStyle {
		#if canImport(AppKit)
		Color(nsColor: .textBackgroundColor)
		#else
		Color(.systemBackground)
		#endif
	}
}

#if os(macOS)
private struct HiddenTitleToolbarModifier: ViewModifier {
	func body(content: Content) -> some View {
		content
			.toolbar(removing: .title)
			.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
	}
}
#endif

private struct TopView: View {
	@Binding var selection: ViewType?
	
	let session: Session
	
	@Environment(ViewState.self) private var viewState
	@Environment(QueueInfo.self) private var queueInfo
	@Environment(FavoritesState.self) private var favoritesState
	
	var body: some View {
		VStack(spacing: 6) {
			SearchField(selection: $selection, searchTerm: viewState.searchTerm)
				.padding(.top, 8)
				.padding(.horizontal, 12)
			List(selection: $selection) {
				Section(header: Text("News")) {
					SidebarRow(title: "New Releases", systemImage: "sparkles")
						.tag(ViewType.newReleases)
					SidebarRow(title: "My Mixes", systemImage: "square.stack")
						.tag(ViewType.myMixes)
				}
				Section(header: Text("Favorites")) {
					SidebarRow(title: "Playlists", systemImage: "music.note.list", count: favoritesState.playlistIds.count)
						.tag(ViewType.favoritePlaylists)
					SidebarRow(title: "Albums", systemImage: "opticaldisc", count: favoritesState.albumIds.count)
						.tag(ViewType.favoriteAlbums)
					SidebarRow(title: "Tracks", systemImage: "music.note", count: favoritesState.trackIds.count)
						.tag(ViewType.favoriteTracks)
					SidebarRow(title: "Videos", systemImage: "film", count: favoritesState.videoIds.count)
						.tag(ViewType.favoriteVideos)
					SidebarRow(title: "Artists", systemImage: "mic", count: favoritesState.artistIds.count)
						.tag(ViewType.favoriteArtists)
				}
			}
			.listStyle(.sidebar)
		}
		.toolbar {
			if viewState.canSnapBack {
				ToolbarItem(placement: .primaryAction) {
					Button {
						viewState.snapBack()
					} label: {
						Image(systemName: "arrow.uturn.backward")
					}
					.help("Back to \(viewState.snapBackTitle)")
				}
			}
		}
	}
}

private struct SidebarRow: View {
	let title: String
	let systemImage: String
	var count: Int? = nil
	
	var body: some View {
		HStack(spacing: 8) {
			Image(systemName: systemImage)
				.font(.system(size: 13))
				.foregroundStyle(.secondary)
				.frame(width: 18, alignment: .center)
			Text(title)
			Spacer(minLength: 4)
			if let count {
				Text("\(count)")
					.font(.system(size: 11, weight: .medium).monospacedDigit())
					.foregroundStyle(.secondary)
					.padding(.horizontal, 6)
					.padding(.vertical, 1)
					.background(
						Capsule()
							.fill(Color.primary.opacity(0.08))
					)
			}
		}
	}
}

private struct SearchField: View {
	@Binding var selection: ViewType?
	
	@Environment(ViewState.self) private var viewState
	@Environment(QueueInfo.self) private var queueInfo
	
	@State private var columnWidths: [Int: CGFloat] = [:]
	@State private var activeDragIndex: Int? = nil
	@State private var activeDragDelta: CGFloat = 0
	@State private var dragStartWidth: CGFloat = 0
	@State private var availableWidth: CGFloat = 800
	
	@State var searchTerm: String
	@FocusState private var isFocused: Bool
	
	var body: some View {
		HStack(spacing: 6) {
			Image(systemName: "magnifyingglass")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
			TextField("Search", text: $searchTerm, onCommit: {
				logger.debug("Search Commit: \(searchTerm)")
				if let link = TidalLink(string: searchTerm) {
					// Ending editing writes the typed text back, so clear it afterwards
					isFocused = false
					Task {
						searchTerm = ""
					}
					viewState.open(link)
					return
				}
				viewState.searchTerm = searchTerm
				if !searchTerm.isEmpty {
					if selection == .search {
						viewState.clearStack()
						viewState.push(view: TidalSwiftView(viewType: .search))
					} else {
						selection = .search
					}
				}
			})
			.textFieldStyle(.plain)
			.focused($isFocused)
			.onAppear {
				// AppKit makes the first text field the window's first responder when it opens.
				// Give that up, so Space can control playback right away.
				Task {
					isFocused = false
				}
			}
			#if canImport(AppKit)
			// Esc gives up focus, so Space can control playback again
			.onExitCommand {
				isFocused = false
			}
			#endif
			.focusedSceneValue(\.searchFieldFocus, $isFocused)
		}
		.padding(.horizontal, 8)
		.padding(.vertical, 6)
		.background(
			RoundedRectangle(cornerRadius: 7, style: .continuous)
				.fill(Color.primary.opacity(0.06))
		)
	}
}

extension FocusedValues {
	@Entry var searchFieldFocus: FocusState<Bool>.Binding?
}

private struct DetailView: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(QueueInfo.self) private var queueInfo
	
	@State private var columnWidths: [Int: CGFloat] = [:]
	@State private var activeDragIndex: Int? = nil
	@State private var activeDragDelta: CGFloat = 0
	@State private var dragStartWidth: CGFloat = 0
	@State private var availableWidth: CGFloat = 800
	
	init(session: Session, player: Player) {
		self.session = session
		self.player = player
		logger.debug("init DetailView")
	}
	
	private var placeHolderView: some View {
		HStack {
			VStack {
				Spacer(minLength: 0)
			}
			Spacer(minLength: 0)
		}
	}
	
	var body: some View {
		Group {
			if viewState.stack.isEmpty {
				placeHolderView
			} else {
				ScrollView(.horizontal) {
					HStack(spacing: 0) {
						ForEach(Array(viewState.stack.enumerated()), id: \.element.id) { index, item in
							let baseWidth = columnWidth(
								at: index,
								availableWidth: availableWidth
							)
							let liveWidth = activeDragIndex == index
								? max(280, dragStartWidth + activeDragDelta)
								: baseWidth
							
							Group {
								if item.viewType.tier >= 1 && item.loadingState == .loading && !hasContent(item) {
									Color.clear
								} else if item.loadingState == .loading && !hasContent(item) {
									VStack(spacing: 0) {
										ColumnHeaderBar(title: item.displayTitle)
										Spacer()
										ProgressView()
											.controlSize(.regular)
										Spacer()
									}
								} else {
									columnContent(for: item.viewType, at: index)
								}
							}
							.environment(\.columnIndex, index)
							.frame(width: liveWidth)
							.frame(maxHeight: .infinity)
							.id(index)
							
							ColumnResizeDivider(
								showsGrabber: index == viewState.stack.count - 1,
								hitZoneWidth: index == viewState.stack.count - 1 ? 15 : 7,
								onDragChanged: { delta in
									var transaction = Transaction()
									transaction.disablesAnimations = true
									withTransaction(transaction) {
										if activeDragIndex != index {
											activeDragIndex = index
											dragStartWidth = baseWidth
										}
										activeDragDelta = delta
									}
								},
								onDragEnded: { delta in
									let finalWidth = max(280, dragStartWidth + delta)
									var transaction = Transaction()
									transaction.disablesAnimations = true
									withTransaction(transaction) {
										columnWidths[index] = finalWidth
										activeDragIndex = nil
										activeDragDelta = 0
									}
								},
								onReset: {
									withAnimation(.easeOut(duration: 0.2)) {
										columnWidths.removeValue(forKey: index)
										if activeDragIndex == index {
											activeDragIndex = nil
											activeDragDelta = 0
										}
									}
								}
							)
						}
					}
					.scrollTargetLayout()
					.frame(minWidth: availableWidth, maxHeight: .infinity, alignment: .leading)
				}
				.modifier(HorizontalColumnScrollModifier(
					stackCount: viewState.stack.count,
					lastItemId: viewState.stack.last?.id,
					loadingStates: viewState.stack.map(\.loadingState),
					scrollRequest: viewState.scrollRequest
				))
			}
		}
		.onGeometryChange(for: CGFloat.self) { proxy in
			proxy.size.width
		} action: { newWidth in
			if abs(availableWidth - newWidth) > 1 {
				availableWidth = newWidth
			}
		}
		#if canImport(AppKit)
		.onExitCommand {
			if viewState.stack.count > 1 {
				viewState.pop()
			}
		}
		#endif
	}
	
	private func columnWidth(at index: Int, availableWidth: CGFloat) -> CGFloat {
		if let customWidth = columnWidths[index] {
			return customWidth
		}
		if viewState.stack.indices.contains(index), viewState.stack[index].viewType == .track {
			// When the album info column hits its 240 pt gate (availableWidth * 0.2 < 240),
			// let the song info column shrink further down to 50% of availableWidth,
			// reserving 32 pt (2 * contentInset) so the album info column + margins fit cleanly on the left.
			return max(availableWidth * 0.50, min(availableWidth * 0.80, availableWidth - 240) - ColumnLayout.contentInset * 2)
		}
		return max(availableWidth * 0.80, 380)
	}
	
	private func hasContent(_ item: TidalSwiftView) -> Bool {
		item.albums != nil ||
		item.playlists != nil ||
		item.tracks != nil ||
		item.videos != nil ||
		item.artists != nil ||
		item.mixes != nil ||
		item.folderItems != nil ||
		item.playlistItems != nil ||
		item.searchResponse != nil ||
		item.track != nil
	}
	
	@ViewBuilder
	private func columnContent(for viewType: ViewType, at columnIndex: Int) -> some View {
		Group {
			// Search
			if viewType == .search {
				SearchView(session: session, player: player)
			}
			
			// News
			else if viewType == .newReleases {
				NewReleases(session: session, player: player)
			} else if viewType == .myMixes {
				MyMixes(session: session, player: player)
			}
			
			// Favorites
			else if viewType == .favoritePlaylists || viewType == .playlistFolder {
				FavoritePlaylists(session: session, player: player)
			} else if viewType == .favoriteAlbums {
				FavoriteAlbums(session: session, player: player)
			} else if viewType == .favoriteTracks {
				FavoriteTracks(session: session, player: player)
			} else if viewType == .favoriteVideos {
				FavoriteVideos(session: session, player: player)
			} else if viewType == .favoriteArtists {
				FavoriteArtists(session: session, player: player)
			}
			
			else if viewType == .offlinePlaylists {
				OfflinePlaylistsView(session: session, player: player)
			} else if viewType == .offlineAlbums {
				OfflineAlbumsView(session: session, player: player)
			} else if viewType == .offlineTracks {
				OfflineTracksView(session: session, player: player)
			} else if viewType == .offlineVideos {
				OfflineVideosView(session: session, player: player)
			}
			
			// Single Things
			else if viewType == .artist {
				ArtistView(session: session, player: player, viewState: viewState, columnIndex: columnIndex)
			} else if viewType == .album {
				AlbumView(session: session, player: player)
			} else if viewType == .playlist {
				PlaylistView(session: session, player: player)
			} else if viewType == .mix {
				MixPlaylistView(session: session, player: player)
			} else if viewType == .track {
				TrackInspectorColumnView(session: session, player: player)
			}
		}
	}
}

private struct ColumnResizeDivider: View {
	var showsGrabber: Bool = false
	var hitZoneWidth: CGFloat = 7
	let onDragChanged: (CGFloat) -> Void
	let onDragEnded: (CGFloat) -> Void
	let onReset: () -> Void
	
	@State private var isHovering = false
	
	var body: some View {
		Divider()
			.overlay(alignment: showsGrabber ? .trailing : .center) {
				ZStack(alignment: showsGrabber ? .trailing : .center) {
					Color.clear
						.frame(width: hitZoneWidth)
					if showsGrabber {
						RoundedRectangle(cornerRadius: 1.5, style: .continuous)
							.fill(Color.primary.opacity(isHovering ? 0.38 : 0.18))
							.frame(width: 3, height: 28)
							.padding(.trailing, 3)
					}
				}
				.contentShape(.rect)
				#if canImport(AppKit)
				.onHover { hovering in
					isHovering = hovering
					if hovering {
						NSCursor.resizeLeftRight.push()
					} else {
						NSCursor.pop()
					}
				}
				#endif
				.onTapGesture(count: 2) {
					onReset()
				}
				.gesture(
					DragGesture(minimumDistance: 1, coordinateSpace: .global)
						.onChanged { value in
							onDragChanged(value.translation.width)
						}
						.onEnded { value in
							onDragEnded(value.translation.width)
						}
				)
			}
	}
}

private struct HorizontalColumnScrollModifier: ViewModifier {
	private struct ScrollTrigger: Equatable {
		let count: Int
		let lastId: String?
		let loadingStates: [LoadingState]
		let request: ColumnScrollRequest?
	}
	
	let stackCount: Int
	let lastItemId: String?
	let loadingStates: [LoadingState]
	let scrollRequest: ColumnScrollRequest?
	
	@State private var scrollPosition = ScrollPosition(idType: Int.self)
	@State private var lastHandledRequest: ColumnScrollRequest?
	@State private var lastScrolledStack: (Int, String?) = (0, nil)
	@State private var lastTargetIndex: Int = 0
	
	func body(content: Content) -> some View {
		content
			.scrollPosition($scrollPosition)
			.task(id: ScrollTrigger(
				count: stackCount,
				lastId: lastItemId,
				loadingStates: loadingStates,
				request: scrollRequest
			)) {
				guard stackCount > 0 else { return }
				
				let targetIndex: Int
				let anchor: UnitPoint
				let isExplicitRequest: Bool
				if let request = scrollRequest, request != lastHandledRequest,
				   request.index >= 0, request.index < stackCount {
					targetIndex = request.index
					anchor = request.index == stackCount - 1 ? .trailing : .leading
					isExplicitRequest = true
				} else if lastScrolledStack.0 != stackCount || lastScrolledStack.1 != lastItemId {
					targetIndex = stackCount - 1
					anchor = .trailing
					isExplicitRequest = false
				} else {
					return
				}
				
				// Wait for the target column's metadata/info to finish loading (ignoring image assets) before scrolling.
				if loadingStates.indices.contains(targetIndex), loadingStates[targetIndex] == .loading {
					return
				}
				
				await Task.yield()
				guard !Task.isCancelled else { return }
				
				if isExplicitRequest, let request = scrollRequest {
					lastHandledRequest = request
				}
				lastScrolledStack = (stackCount, lastItemId)
				let pageDistance = max(1, abs(targetIndex - lastTargetIndex))
                let duration = min(0.8, Double(pageDistance) * 0.55)
				lastTargetIndex = targetIndex
				
				withAnimation(.easeOut(duration: duration)) {
					scrollPosition.scrollTo(id: targetIndex, anchor: anchor)
				}
			}
	}
}
