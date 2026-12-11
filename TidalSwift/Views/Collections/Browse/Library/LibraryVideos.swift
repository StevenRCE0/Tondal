//
//  LibraryVideos.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

private let videoSortOptions: [CollectionSortOption<VideoSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Release Date", value: .releaseDate),
	.init(title: "Duration", value: .duration),
	.init(title: "Popularity", value: .popularity)
]

struct LibraryVideos: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(Offline.self) private var offline
	@Environment(\.columnID) private var columnID
	
	@State private var filter = VideoFilter()
	
	private var allVideos: [Video] {
		viewState.view(id: columnID)?.videos ?? []
	}
	
	private var filteredVideos: [Video] {
		allVideos
			.filter { filter.matches($0, isOffline: { offline.isVideoOffline(video: $0) }) }
			.sortedVideos(by: sortingState.libraryVideoSorting)
			.reversed(sortingState.libraryVideoReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = videoSortOptions.first { $0.value == sortingState.libraryVideoSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.libraryVideoReversed,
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
							ForEach(videos) { VideoGridItem(video: $0, showArtist: true, session: session, player: player) }
						}
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}
