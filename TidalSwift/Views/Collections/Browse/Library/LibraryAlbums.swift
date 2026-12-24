import SwiftUI
import TidalSwiftLib

private let albumSortOptions: [CollectionSortOption<MediaAlbumSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Release Date", value: .releaseDate),
	.init(title: "Duration", value: .duration),
	.init(title: "Popularity", value: .popularity),
	.init(title: "Random Order", value: .random)
]

struct LibraryAlbums: View {
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(\.columnID) private var columnID
	
	@State private var filter = AlbumFilter()
	@State private var randomOrder = RandomOrder()
	@State private var displayedAlbums: [MediaAlbum] = []
	
	private var allAlbums: [MediaAlbum] {
		viewState.view(id: columnID)?.albums ?? []
	}
	
	private func updateDisplayedAlbums() {
		let base: [MediaAlbum]
		if filter.hasActiveFilters {
			base = allAlbums.filter { filter.matches($0, isOffline: { offline?.isOffline(album: $0.id) ?? false }) }
		} else {
			base = allAlbums
		}
		displayedAlbums = base
			.sortedAlbums(by: sortingState.libraryAlbumSorting, randomOrder: randomOrder)
			.reversed(sortingState.libraryAlbumReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = albumSortOptions.first { $0.value == sortingState.libraryAlbumSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.libraryAlbumReversed && sortingState.libraryAlbumSorting.isDirectional,
			filterParts: filter.summaryParts,
			searchScope: filter.trimmedSearchText.isEmpty ? nil : "albums"
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: CollectionSummaryBuilder.title("Albums", searchingFor: filter.trimmedSearchText),
				summaryDescription: summaryDescription,
				subtitle: viewState.view(id: columnID)?.albums != nil && filter.trimmedSearchText.isEmpty ? CollectionSummaryBuilder.countSubtitle(filteredCount: displayedAlbums.count, totalCount: allAlbums.count, singular: "Album", plural: "Albums") : nil,
				hasActiveFilters: filter.hasActiveOptions,
				onResetFilters: { filter.resetOptions() }
			) {
				AlbumFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.libraryAlbumSorting,
					sortOptions: albumSortOptions,
					sortReversed: $sortingState.libraryAlbumReversed
				)
			}
			.onChange(of: viewState.collectionFilterText, initial: true) { _, newValue in
				filter.searchText = newValue
			}
			.onAppear {
				updateDisplayedAlbums()
			}
			.onChange(of: CollectionChangeKey(count: allAlbums.count, firstId: allAlbums.first?.id, lastId: allAlbums.last?.id, loadingState: viewState.view(id: columnID)?.loadingState)) { _, _ in
				updateDisplayedAlbums()
			}
			.onChange(of: filter) { _, _ in
				updateDisplayedAlbums()
			}
			.onChange(of: sortingState.libraryAlbumSorting) { _, _ in
				updateDisplayedAlbums()
			}
			.onChange(of: sortingState.libraryAlbumReversed) { _, _ in
				updateDisplayedAlbums()
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(id: columnID)?.albums != nil {
						CollectionGrid(rowSpacing: 28, items: .albums(displayedAlbums)) {
							ForEach(displayedAlbums) { AlbumGridItem(album: $0, showArtists: true, player: player) }
						}
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}

struct CollectionChangeKey: Equatable {
	let count: Int
	let firstId: MediaID?
	let lastId: MediaID?
	let loadingState: LoadingState?
}
