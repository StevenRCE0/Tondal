import SwiftUI
import TidalSwiftLib

private let playlistSortOptions: [CollectionSortOption<MediaPlaylistSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Last Updated", value: .lastUpdated),
	.init(title: "Created", value: .created),
	.init(title: "Type", value: .type),
	.init(title: "Random Order", value: .random)
]

struct LibraryPlaylists: View {
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.columnID) private var columnID
	@Environment(Offline.self) private var offline: Offline?
	
	@State private var filter = PlaylistFilter()
	@State private var randomOrder = RandomOrder()
	
	private var folder: PlaylistFolder? {
		viewState.view(id: columnID)?.viewType == .playlistFolder ? viewState.view(id: columnID)?.folder : nil
	}
	
	private var folderItems: [LibraryPlaylistItem]? {
		viewState.view(id: columnID)?.folderItems
	}
	
	private var showsFolders: Bool {
		folderItems != nil && (folder != nil || sortingState.libraryPlaylistShowsFolders)
	}
	
	private var currentSubtitle: String? {
		guard filter.trimmedSearchText.isEmpty else { return nil }
		if let folderItems, showsFolders {
			let folders = filteredFolders(folderItems.folders(in: folder?.id))
			let playlists = filteredPlaylists(folderItems.playlists(in: folder?.id))
			return countText(folders: folders.count, playlists: playlists.count)
		} else if let playlists = viewState.view(id: columnID)?.playlists {
			return countText(folders: 0, playlists: filteredPlaylists(playlists).count)
		}
		return nil
	}
	
	private var summaryDescription: String {
		let sortTitle = playlistSortOptions.first { $0.value == sortingState.libraryPlaylistSorting }?.title
		let query = filter.trimmedSearchText
		var filterParts = filter.summaryParts
		if folder != nil && !query.isEmpty {
			filterParts.append("matching “\(query)”")
		}
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.libraryPlaylistReversed && sortingState.libraryPlaylistSorting.isDirectional,
			filterParts: filterParts,
			searchScope: folder == nil && !query.isEmpty ? "playlists" : nil
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		
		VStack(spacing: 0) {
			CollectionControlBar(
				subtitle: currentSubtitle,
				hasActiveFilters: filter.hasActiveOptions,
				onResetFilters: { filter.resetOptions() }
			) {
				title
			} trailingContent: {
				ViewThatFits(in: .horizontal) {
					HStack(spacing: Header.itemSpacing) {
						if folder == nil && folderItems != nil {
							folderModePicker
						}
						if folderItems != nil {
							newFolderButton
						}
						if browser.canEditPlaylists {
							newPlaylistButton
						}
					}
					.fixedSize(horizontal: true, vertical: false)
					
					HeaderMoreMenu {
						if folder == nil && folderItems != nil {
							Picker("View", selection: $sortingState.libraryPlaylistShowsFolders) {
								Text("Folders").tag(true)
								Text("All").tag(false)
							}
							.pickerStyle(.inline)
							Divider()
						}
						if folderItems != nil {
							newFolderButton
						}
						if browser.canEditPlaylists {
							newPlaylistButton
						}
					}
				}
			} filterColumns: {
				PlaylistFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.libraryPlaylistSorting,
					sortOptions: playlistSortOptions,
					sortReversed: $sortingState.libraryPlaylistReversed
				)
			}
			.onChange(of: viewState.collectionFilterText, initial: true) { _, newValue in
				filter.searchText = newValue
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if let folderItems, showsFolders {
						let folders = filteredFolders(folderItems.folders(in: folder?.id))
						let playlists = sorted(filteredPlaylists(folderItems.playlists(in: folder?.id)))
						CollectionGrid(items: .playlists(playlists, after: folders.count)) {
							ForEach(folders) { PlaylistFolderGridItem(folder: $0) }
							ForEach(playlists) { PlaylistGridItem(playlist: $0, player: player) }
						}
					} else if let playlists = viewState.view(id: columnID)?.playlists {
						let playlists = sorted(filteredPlaylists(playlists))
						CollectionGrid(items: .playlists(playlists)) {
							ForEach(playlists) { PlaylistGridItem(playlist: $0, player: player) }
						}
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
	
	private var folderModePicker: some View {
		@Bindable var sortingState = sortingState
		return Picker(selection: $sortingState.libraryPlaylistShowsFolders, label: EmptyView()) {
			Text("Folders").tag(true)
			Text("All").tag(false)
		}
		.labelsHidden()
		.pickerStyle(.segmented)
		.controlSize(.small)
		.fixedSize()
	}
	
	private var newFolderButton: some View {
		Button {
			playlistEditingValues.folderSheet = .newFolder(parentId: showsFolders ? folder?.id : nil, moving: nil)
		} label: {
			Text("New Folder…")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
		}
		.buttonStyle(.plain)
	}
	
	private var newPlaylistButton: some View {
		Button {
			playlistEditingValues.folderSheet = .newPlaylist(folderId: showsFolders ? folder?.id : nil)
		} label: {
			Text("New Playlist…")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
		}
		.buttonStyle(.plain)
	}
	
	@ViewBuilder private var title: some View {
		if let folder {
			HStack(spacing: Header.itemSpacing) {
				Button {
					viewState.show(folder: nil)
				} label: {
					Text("Playlists")
						.foregroundStyle(.secondary)
				}
				.buttonStyle(.plain)
				ForEach(folderItems?.path(to: folder.id).dropLast() ?? []) { parent in
					Text("›")
						.foregroundStyle(.secondary)
					Button {
						viewState.show(folder: parent)
					} label: {
						Text(parent.name)
							.foregroundStyle(.secondary)
					}
					.buttonStyle(.plain)
				}
				Text("›")
					.foregroundStyle(.secondary)
				Text(folder.name)
				if !summaryDescription.isEmpty {
					Text(summaryDescription)
						.font(.system(size: 16, weight: .regular))
						.foregroundStyle(.secondary)
				}
			}
			.font(.serifHeading(size: 20, weight: .semibold))
			.lineLimit(1)
			.truncationMode(.tail)
		} else {
			CollectionTitleText(
				title: CollectionSummaryBuilder.title("Playlists", searchingFor: filter.trimmedSearchText),
				summaryDescription: summaryDescription
			)
		}
	}
	
	private func countText(folders: Int, playlists: Int) -> String {
		let playlistText = "\(playlists) \(playlists == 1 ? "Playlist" : "Playlists")"
		guard folders > 0 else {
			return playlistText
		}
		return "\(folders) \(folders == 1 ? "Folder" : "Folders"), \(playlistText)"
	}
	
	private func filteredFolders(_ folders: [PlaylistFolder]) -> [PlaylistFolder] {
		let query = filter.trimmedSearchText
		guard !query.isEmpty else { return folders }
		return folders.filter { $0.name.localizedCaseInsensitiveContains(query) }
	}
	
	private func filteredPlaylists(_ playlists: [MediaPlaylist]) -> [MediaPlaylist] {
		playlists.filter { filter.matches($0, isOffline: { offline?.isOffline(playlist: $0.id) ?? false }) }
	}
	
	private func sorted(_ playlists: [MediaPlaylist]) -> [MediaPlaylist] {
		playlists.sortedPlaylists(by: sortingState.libraryPlaylistSorting, randomOrder: randomOrder).reversed(sortingState.libraryPlaylistReversed)
	}
}
