//
//  CollectionFilterColumns.swift
//  TidalSwift
//
//  Created by Antigravity on 08.12.26.
//

import SwiftUI

struct AlbumFilterColumns<SortValue: Hashable>: View {
	@Binding var filter: AlbumFilter
	var sortSelection: Binding<SortValue>?
	var sortOptions: [CollectionSortOption<SortValue>] = []
	var sortReversed: Binding<Bool>?
	var showOfflineToggle = true
	
	var body: some View {
		if let sortSelection, let sortReversed, !sortOptions.isEmpty {
			CollectionSortColumn(
				sortSelection: sortSelection,
				sortOptions: sortOptions,
				sortReversed: sortReversed
			)
		}
		
		ReleaseEraFilterColumn(releaseEra: $filter.releaseEra)
		
		AudioFormatFilterColumn(audioFormats: $filter.audioFormats)
		
		FilterColumn(title: "Details") {
			VStack(alignment: .leading, spacing: Filter.sectionSpacing) {
				Picker("Type", selection: $filter.releaseType) {
					ForEach(AlbumReleaseTypeFilter.allCases) { type in
						Text(type.title).tag(type)
					}
				}
				.labelsHidden()
				#if canImport(AppKit)
				.pickerStyle(.radioGroup)
				#endif
				.controlSize(.small)
				
				ExplicitFilterChips(explicit: $filter.explicit)
				
				if showOfflineToggle {
					Toggle("Downloaded Only", isOn: $filter.offlineOnly)
						#if canImport(AppKit)
						.toggleStyle(.checkbox)
						#endif
						.controlSize(.small)
				}
			}
		}
	}
}

struct TrackFilterColumns<SortValue: Hashable>: View {
	@Binding var filter: TrackFilter
	@Binding var sortSelection: SortValue
	let sortOptions: [CollectionSortOption<SortValue>]
	@Binding var sortReversed: Bool
	var showOfflineToggle = true
	
	var body: some View {
		CollectionSortColumn(
			sortSelection: $sortSelection,
			sortOptions: sortOptions,
			sortReversed: $sortReversed
		)
		
		ReleaseEraFilterColumn(releaseEra: $filter.releaseEra)
		
		AudioFormatFilterColumn(audioFormats: $filter.audioFormats)
		
		FilterColumn(title: "Details") {
			VStack(alignment: .leading, spacing: Filter.sectionSpacing) {
				Picker("Duration", selection: $filter.duration) {
					ForEach(TrackDurationFilter.allCases) { duration in
						Text(duration.title).tag(duration)
					}
				}
				.labelsHidden()
				#if canImport(AppKit)
				.pickerStyle(.radioGroup)
				#endif
				.controlSize(.small)
				
				ExplicitFilterChips(explicit: $filter.explicit)
				
				if showOfflineToggle {
					Toggle("Downloaded Only", isOn: $filter.offlineOnly)
						#if canImport(AppKit)
						.toggleStyle(.checkbox)
						#endif
						.controlSize(.small)
				}
			}
		}
	}
}

struct PlaylistFilterColumns<SortValue: Hashable>: View {
	@Binding var filter: PlaylistFilter
	@Binding var sortSelection: SortValue
	let sortOptions: [CollectionSortOption<SortValue>]
	@Binding var sortReversed: Bool
	var showOfflineToggle = true
	
	var body: some View {
		CollectionSortColumn(
			sortSelection: $sortSelection,
			sortOptions: sortOptions,
			sortReversed: $sortReversed
		)
		
		FilterColumn(title: "Type") {
			Picker("Type", selection: $filter.type) {
				ForEach(PlaylistTypeFilter.allCases) { type in
					Text(type.title).tag(type)
				}
			}
			.labelsHidden()
			#if canImport(AppKit)
			.pickerStyle(.radioGroup)
			#endif
			.controlSize(.small)
		}
		
		FilterColumn(title: "Visibility") {
			VStack(alignment: .leading, spacing: Filter.sectionSpacing) {
				Picker("Visibility", selection: $filter.visibility) {
					ForEach(PlaylistVisibilityFilter.allCases) { visibility in
						Text(visibility.title).tag(visibility)
					}
				}
				.labelsHidden()
				#if canImport(AppKit)
				.pickerStyle(.radioGroup)
				#endif
				.controlSize(.small)
				
				if showOfflineToggle {
					Toggle("Downloaded Only", isOn: $filter.offlineOnly)
						#if canImport(AppKit)
						.toggleStyle(.checkbox)
						#endif
						.controlSize(.small)
				}
			}
		}
	}
}

struct VideoFilterColumns<SortValue: Hashable>: View {
	@Binding var filter: VideoFilter
	@Binding var sortSelection: SortValue
	let sortOptions: [CollectionSortOption<SortValue>]
	@Binding var sortReversed: Bool
	var showOfflineToggle = true
	
	var body: some View {
		CollectionSortColumn(
			sortSelection: $sortSelection,
			sortOptions: sortOptions,
			sortReversed: $sortReversed
		)
		
		ReleaseEraFilterColumn(releaseEra: $filter.releaseEra)
		
		FilterColumn(title: "Details") {
			VStack(alignment: .leading, spacing: Filter.itemSpacing) {
				ExplicitFilterChips(explicit: $filter.explicit)
				
				if showOfflineToggle {
					Toggle("Downloaded Only", isOn: $filter.offlineOnly)
						#if canImport(AppKit)
						.toggleStyle(.checkbox)
						#endif
						.controlSize(.small)
				}
			}
		}
	}
}

struct ArtistFilterColumns<SortValue: Hashable>: View {
	@Binding var sortSelection: SortValue
	let sortOptions: [CollectionSortOption<SortValue>]
	@Binding var sortReversed: Bool
	
	var body: some View {
		CollectionSortColumn(
			sortSelection: $sortSelection,
			sortOptions: sortOptions,
			sortReversed: $sortReversed
		)
	}
}
