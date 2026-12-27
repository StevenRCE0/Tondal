import SwiftUI
import TidalSwiftLib

enum AddToPlaylistSelection: Hashable {
	case newPlaylist
	case playlist(MediaID)
}

struct AddToPlaylistView: View {
	static let windowID = "add-to-playlist"

	let player: Player

	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(AccountBrowser.self) private var browser
	#if os(macOS)
	@Environment(\.dismissWindow) private var dismissWindow
	#else
	@Environment(\.dismiss) private var dismiss
	#endif

	@State private var playlists: [MediaPlaylist]?
	@State private var loadingState: LoadingState = .loading
	@State private var selection: AddToPlaylistSelection?
	@State private var searchText = ""
	@State private var isSearchFocused = false
	@State private var sidebarIconCenterX: CGFloat?
	@AppStorage("AddToPlaylistLastPlaylist") private var lastPlaylistId = ""

	private var items: [MediaPlaylistItem] {
		playlistEditingValues.itemsToAdd
	}

	private var filteredPlaylists: [MediaPlaylist] {
		let query = searchText.trimmingCharacters(in: .whitespaces)
		guard !query.isEmpty else { return playlists ?? [] }
		return (playlists ?? []).filter {
			$0.title.localizedCaseInsensitiveContains(query)
				|| ($0.description?.localizedCaseInsensitiveContains(query) ?? false)
		}
	}

	var body: some View {
		FixedSidebarLayout {
			sidebar
		} detail: {
			detail
		}
		.navigationTitle("Add to Playlist")
		.frame(minWidth: 760, minHeight: 440)
		.loadingTask(id: playlistEditingValues.addRequestCount) {
			await loadPlaylists()
		}
	}

	private var sidebar: some View {
		VStack(spacing: Sidebar.spacing) {
			#if canImport(AppKit)
			NativeSearchField(
				prompt: "Search Playlists",
				text: $searchText,
				isFocused: $isSearchFocused,
				iconCenterX: sidebarIconCenterX
			)
				.padding(.vertical, Sidebar.verticalPadding)
				.padding(.horizontal, Sidebar.horizontalPadding)
			#endif
			playlistList
		}
	}

	private var playlistList: some View {
		List(selection: $selection) {
			Section {
				SidebarRow(title: "New Playlist", systemImage: "plus", iconCenterX: $sidebarIconCenterX)
					.tag(AddToPlaylistSelection.newPlaylist)
			}
			Section("Playlists") {
				ForEach(filteredPlaylists) { playlist in
					PlaylistSidebarRow(playlist: playlist)
						.tag(AddToPlaylistSelection.playlist(playlist.id))
				}
			}
		}
		.listStyle(.sidebar)
		.scrollEdgeDivider()
		#if !canImport(AppKit)
		.searchable(text: $searchText, placement: .sidebar, prompt: "Search Playlists")
		#endif
		.overlay {
			if playlists == nil && loadingState == .loading {
				ProgressView()
			} else if playlists == nil {
				Text("Couldn't load playlists")
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
			} else if filteredPlaylists.isEmpty && !searchText.isEmpty {
				Text("No Playlists")
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
			}
		}
	}

	@ViewBuilder
	private var detail: some View {
		switch selection {
		case .newPlaylist:
			NewPlaylistDetail(items: items) { playlist in
				finish(adding: playlist)
			}
		case let .playlist(id):
			if let playlist = playlists?.first(where: { $0.id == id }) {
				AddToPlaylistDetail(playlist: playlist, items: items, player: player) {
					finish(adding: playlist)
				}
				.id(id)
			} else {
				placeholder
			}
		case nil:
			placeholder
		}
	}

	private var placeholder: some View {
		VStack(spacing: Sheet.fieldSpacing) {
			Text("Choose a Playlist")
				.font(.system(size: 13, weight: .medium))
			Text("\(items.countDescription) to add")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	private func loadPlaylists() async {
		loadingState = .loading
		let loaded: [MediaPlaylist]?
		if let session = browser.session {
			let userId = await session.userId
			loaded = await session.favorites?.userPlaylists()?.map { $0.media(userId: userId) }
		} else {
			loaded = try? await browser.service.libraryPlaylists().filter(\.isOwnedByUser)
		}
		if let loaded {
			playlists = loaded
		}
		loadingState = loaded == nil ? .error : .successful
		if case let .playlist(id) = selection, playlists?.contains(where: { $0.id == id }) ?? false {
			return
		}
		if selection == .newPlaylist {
			return
		}
		if let last = playlists?.first(where: { $0.id.value == lastPlaylistId }) {
			selection = .playlist(last.id)
		} else if let first = playlists?.first {
			selection = .playlist(first.id)
		} else {
			selection = .newPlaylist
		}
	}

	private func finish(adding playlist: MediaPlaylist) {
		lastPlaylistId = playlist.id.value
		#if os(macOS)
		dismissWindow()
		#else
		dismiss()
		#endif
	}
}

struct PlaylistSidebarRow: View {
	let playlist: MediaPlaylist

	@Environment(AccountBrowser.self) private var browser

	var body: some View {
		HStack(spacing: ListRow.iconSpacing) {
			Group {
				if let url = browser.artworkURL(playlist.artwork, size: 160) {
					AsyncImage(url: url, maxPixelSize: 80)
						.aspectRatio(contentMode: .fill)
				} else {
					Rectangle()
						.fill(Artwork.placeholder)
						.overlay {
							Image(systemName: "music.note.list")
								.font(.system(size: 10))
								.foregroundStyle(.tertiary)
						}
				}
			}
			.frame(width: 28, height: 28)
			.clipped()
			.cornerRadius(4)
			.accessibilityHidden(true)

			VStack(alignment: .leading, spacing: 1) {
				Text(playlist.title)
					.lineLimit(1)
				Text(playlist.trackCount == 1 ? "1 Track" : "\(playlist.trackCount) Tracks")
					.font(.system(size: 10))
					.foregroundStyle(.secondary)
			}
		}
		.padding(.vertical, 1)
	}
}

extension View {
	func appEnvironment(_ browser: AccountBrowser, window: BrowserWindow, appModel: TidalSwiftAppModel) -> some View {
		self
			.environment(appModel)
			.environment(appModel.accounts)
			.environment(browser)
			.environment(browser.streaming)
			.environment(browser.offline)
			.environment(browser.library)
			.environment(window.viewState)
			.environment(browser.sortingState)
			.environment(window.playlistEditingValues)
			.environment(appModel.player.playbackInfo)
			.environment(appModel.player.queueInfo)
			.environment(appModel.player.audioDeviceManager)
			.environment(appModel.player.sonosManager)
			.environment(browser.session?.helpers.downloadStatus)
	}
}
