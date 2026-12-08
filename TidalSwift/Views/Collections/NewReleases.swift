//
//  NewReleases.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 05.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct NewReleases: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filter = AlbumFilter()
	
	private var allAlbums: [Album] {
		viewState.view(at: columnIndex)?.albums ?? []
	}
	
	private var filteredAlbums: [Album] {
		allAlbums.filter { filter.matches($0, isOffline: { offline.isAlbumOffline(album: $0) }) }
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
				subtitle: viewState.view(at: columnIndex)?.albums != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: albums.count, totalCount: allAlbums.count, singular: "Release", plural: "Releases") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter releases or artists…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				Toggle("Include EPs & Singles", isOn: $viewState.newReleasesIncludeEps)
					#if canImport(AppKit)
					.toggleStyle(.checkbox)
					#endif
					.controlSize(.small)
			} filterColumns: {
				AlbumFilterColumns<Int>(filter: $filter)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.albums != nil {
						AlbumGrid(albums: albums, showArtists: true, showReleaseDate: true, session: session, player: player)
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
