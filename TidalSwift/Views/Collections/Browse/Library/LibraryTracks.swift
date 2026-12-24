import SwiftUI
import TidalSwiftLib

private let trackSortOptions: [CollectionSortOption<MediaTrackSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Album", value: .album),
	.init(title: "Release Date", value: .albumReleaseDate),
	.init(title: "Popularity", value: .popularity),
	.init(title: "Random Order", value: .random)
]

struct LibraryTracks: View {
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(\.columnID) private var columnID
	
	@AppStorage("FavoriteTracksShowCovers") private var showsCovers = true
	@State private var filter = TrackFilter()
	@State private var randomOrder = RandomOrder()
	@State private var displayedTracks: [MediaTrack] = []
	
	private var allTracks: [MediaTrack] {
		viewState.view(id: columnID)?.tracks ?? []
	}
	
	private func updateDisplayedTracks() {
		let base: [MediaTrack]
		if filter.hasActiveFilters {
			base = allTracks.filter { filter.matches($0, isOffline: { offline?.isOffline(track: $0.id) ?? false }) }
		} else {
			base = allTracks
		}
		displayedTracks = base
			.sortedTracks(by: sortingState.libraryTrackSorting, randomOrder: randomOrder)
			.reversed(sortingState.libraryTrackReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = trackSortOptions.first { $0.value == sortingState.libraryTrackSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.libraryTrackReversed && sortingState.libraryTrackSorting.isDirectional,
			filterParts: filter.summaryParts,
			searchScope: filter.trimmedSearchText.isEmpty ? nil : "tracks"
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: CollectionSummaryBuilder.title("Tracks", searchingFor: filter.trimmedSearchText),
				summaryDescription: summaryDescription,
				subtitle: viewState.view(id: columnID)?.tracks != nil && filter.trimmedSearchText.isEmpty ? CollectionSummaryBuilder.countSubtitle(filteredCount: displayedTracks.count, totalCount: allTracks.count, singular: "Track", plural: "Tracks") : nil,
				hasActiveFilters: filter.hasActiveOptions,
				showsGridSizeSlider: false,
				showsCovers: $showsCovers,
				onResetFilters: { filter.resetOptions() }
			) {
				TrackFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.libraryTrackSorting,
					sortOptions: trackSortOptions,
					sortReversed: $sortingState.libraryTrackReversed
				)
			}
			.onChange(of: viewState.collectionFilterText, initial: true) { _, newValue in
				filter.searchText = newValue
			}
			.onAppear {
				updateDisplayedTracks()
			}
			.onChange(of: CollectionChangeKey(count: allTracks.count, firstId: allTracks.first?.id, lastId: allTracks.last?.id, loadingState: viewState.view(id: columnID)?.loadingState)) { _, _ in
				updateDisplayedTracks()
			}
			.onChange(of: filter) { _, _ in
				updateDisplayedTracks()
			}
			.onChange(of: sortingState.libraryTrackSorting) { _, _ in
				updateDisplayedTracks()
			}
			.onChange(of: sortingState.libraryTrackReversed) { _, _ in
				updateDisplayedTracks()
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(id: columnID)?.tracks != nil {
						TrackList(tracks: displayedTracks,
								  showCover: showsCovers, showAlbumTrackNumber: false,
								  showArtist: true, showAlbum: true, playlist: nil,
								  player: player,
								  showsTrackNumbers: false)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}
