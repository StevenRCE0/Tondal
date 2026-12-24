import SwiftUI

struct NewReleases: View {
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(\.columnID) private var columnID
	
	@State private var filter = AlbumFilter()
	
	private var allAlbums: [MediaAlbum] {
		viewState.view(id: columnID)?.albums ?? []
	}
	
	private var filteredAlbums: [MediaAlbum] {
		allAlbums.filter { filter.matches($0, isOffline: { offline?.isOffline(album: $0.id) ?? false }) }
	}
	
	private var summaryDescription: String {
		CollectionSummaryBuilder.description(
			sortTitle: nil,
			sortReversed: false,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var viewState = viewState
		let albums = filteredAlbums
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "New Releases",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(id: columnID)?.albums != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: albums.count, totalCount: allAlbums.count, singular: "Release", plural: "Releases") : nil,
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				Toggle("Include EPs & Singles", isOn: $viewState.newReleasesIncludeEps)
					#if canImport(AppKit)
					.toggleStyle(.checkbox)
					#endif
					.controlSize(.small)
			} filterColumns: {
				AlbumFilterColumns<MediaAlbumSorting>(filter: $filter)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(id: columnID)?.albums != nil {
						CollectionGrid(rowSpacing: 28, items: .albums(albums)) {
							ForEach(albums) { AlbumGridItem(album: $0, showArtists: true, showReleaseDate: true, player: player) }
						}
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
		.onChange(of: viewState.newReleasesIncludeEps, initial: true) {
			viewState.refreshCurrentView()
		}
	}
}
