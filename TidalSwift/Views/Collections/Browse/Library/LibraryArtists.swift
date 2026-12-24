import SwiftUI
import TidalSwiftLib

private let artistSortOptions: [CollectionSortOption<MediaArtistSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Name", value: .name),
	.init(title: "Popularity", value: .popularity),
	.init(title: "Random Order", value: .random)
]

struct LibraryArtists: View {
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(\.columnID) private var columnID
	
	@State private var randomOrder = RandomOrder()
	
	private var allArtists: [MediaArtist] {
		viewState.view(id: columnID)?.artists ?? []
	}
	
	private var trimmedQuery: String {
		viewState.collectionFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	private var filteredArtists: [MediaArtist] {
		let matching = trimmedQuery.isEmpty ? allArtists : allArtists.filter {
			$0.name.localizedCaseInsensitiveContains(trimmedQuery)
		}
		return matching.sortedArtists(by: sortingState.libraryArtistSorting, randomOrder: randomOrder).reversed(sortingState.libraryArtistReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = artistSortOptions.first { $0.value == sortingState.libraryArtistSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.libraryArtistReversed && sortingState.libraryArtistSorting.isDirectional,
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
							ForEach(artists) { ArtistGridItem(artist: $0, player: player) }
						}
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}
