//
//  LibraryArtists.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

private let artistSortOptions: [CollectionSortOption<ArtistSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Name", value: .name),
	.init(title: "Popularity", value: .popularity)
]

struct LibraryArtists: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(\.columnID) private var columnID
	
	private var allArtists: [Artist] {
		viewState.view(id: columnID)?.artists ?? []
	}
	
	private var trimmedQuery: String {
		viewState.collectionFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	private var filteredArtists: [Artist] {
		let matching = trimmedQuery.isEmpty ? allArtists : allArtists.filter {
			$0.name.localizedCaseInsensitiveContains(trimmedQuery)
		}
		return matching.sortedArtists(by: sortingState.libraryArtistSorting).reversed(sortingState.libraryArtistReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = artistSortOptions.first { $0.value == sortingState.libraryArtistSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.libraryArtistReversed,
			filterParts: [],
			searchScope: trimmedQuery.isEmpty ? nil : "artists"
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		let artists = filteredArtists
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: CollectionSummaryBuilder.title("Artists", searchingFor: trimmedQuery),
				summaryDescription: summaryDescription,
				subtitle: viewState.view(id: columnID)?.artists != nil && trimmedQuery.isEmpty ? CollectionSummaryBuilder.countSubtitle(filteredCount: artists.count, totalCount: allArtists.count, singular: "Artist", plural: "Artists") : nil,
			) {
				ArtistFilterColumns(
					sortSelection: $sortingState.libraryArtistSorting,
					sortOptions: artistSortOptions,
					sortReversed: $sortingState.libraryArtistReversed
				)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(id: columnID)?.artists != nil {
						CollectionGrid(items: .artists(artists)) {
							ForEach(artists) { ArtistGridItem(artist: $0, session: session, player: player) }
						}
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}
