import SwiftUI
import TidalSwiftLib

private let videoSortOptions: [CollectionSortOption<MediaVideoSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Release Date", value: .releaseDate),
	.init(title: "Duration", value: .duration),
	.init(title: "Popularity", value: .popularity),
	.init(title: "Random Order", value: .random)
]

struct LibraryVideos: View {
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(\.columnID) private var columnID
	
	@State private var filter = VideoFilter()
	@State private var randomOrder = RandomOrder()
	
	private var allVideos: [MediaVideo] {
		viewState.view(id: columnID)?.videos ?? []
	}
	
	private var filteredVideos: [MediaVideo] {
		allVideos
			.filter { filter.matches($0, isOffline: { offline?.isOffline(video: $0.id) ?? false }) }
			.sortedVideos(by: sortingState.libraryVideoSorting, randomOrder: randomOrder)
			.reversed(sortingState.libraryVideoReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = videoSortOptions.first { $0.value == sortingState.libraryVideoSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.libraryVideoReversed && sortingState.libraryVideoSorting.isDirectional,
			filterParts: filter.summaryParts,
			searchScope: filter.trimmedSearchText.isEmpty ? nil : "videos"
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		let videos = filteredVideos
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: CollectionSummaryBuilder.title("Videos", searchingFor: filter.trimmedSearchText),
				summaryDescription: summaryDescription,
				subtitle: viewState.view(id: columnID)?.videos != nil && filter.trimmedSearchText.isEmpty ? CollectionSummaryBuilder.countSubtitle(filteredCount: videos.count, totalCount: allVideos.count, singular: "Video", plural: "Videos") : nil,
				hasActiveFilters: filter.hasActiveOptions,
				onResetFilters: { filter.resetOptions() }
			) {
				VideoFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.libraryVideoSorting,
					sortOptions: videoSortOptions,
					sortReversed: $sortingState.libraryVideoReversed
				)
			}
			.onChange(of: viewState.collectionFilterText, initial: true) { _, newValue in
				filter.searchText = newValue
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(id: columnID)?.videos != nil {
						CollectionGrid {
							ForEach(videos) { VideoGridItem(video: $0, showArtist: true, player: player) }
						}
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}
