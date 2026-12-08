//
//  CollectionFilterColumns.swift
//  TidalSwift
//
//  Created by Antigravity on 08.12.26.
//

import SwiftUI

struct FilterFlowLayout: Layout {
	var spacing: CGFloat = 6
	var lineSpacing: CGFloat = 6
	
	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let maxWidth = proposal.width ?? .infinity
		var currentX: CGFloat = 0
		var currentY: CGFloat = 0
		var lineHeight: CGFloat = 0
		var totalWidth: CGFloat = 0
		
		for subview in subviews {
			let size = subview.sizeThatFits(.unspecified)
			if currentX > 0 && currentX + size.width > maxWidth {
				currentX = 0
				currentY += lineHeight + lineSpacing
				lineHeight = 0
			}
			currentX += size.width + spacing
			lineHeight = max(lineHeight, size.height)
			totalWidth = max(totalWidth, currentX - spacing)
		}
		
		return CGSize(width: proposal.width ?? totalWidth, height: currentY + lineHeight)
	}
	
	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		var currentX = bounds.minX
		var currentY = bounds.minY
		var lineHeight: CGFloat = 0
		
		for subview in subviews {
			let size = subview.sizeThatFits(.unspecified)
			if currentX > bounds.minX && currentX + size.width > bounds.maxX {
				currentX = bounds.minX
				currentY += lineHeight + lineSpacing
				lineHeight = 0
			}
			subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
			currentX += size.width + spacing
			lineHeight = max(lineHeight, size.height)
		}
	}
}

struct FilterColumn<Content: View>: View {
	let title: String
	@ViewBuilder let content: () -> Content
	
	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text(title)
				.font(.system(size: 11, weight: .semibold))
				.foregroundStyle(.secondary)
				.textCase(.uppercase)
			content()
		}
		.fixedSize(horizontal: true, vertical: false)
		.frame(minWidth: 110, alignment: .leading)
	}
}

struct FilterChip: View {
	let title: String
	var systemImage: String? = nil
	let isSelected: Bool
	let action: () -> Void
	
	var body: some View {
		Button(action: action) {
			HStack(spacing: 4) {
				if let systemImage {
					Image(systemName: systemImage)
						.font(.system(size: 10, weight: .medium))
				}
				Text(title)
					.font(.system(size: 11, weight: isSelected ? .medium : .regular))
			}
			.padding(.horizontal, 9)
			.padding(.vertical, 4)
			.foregroundStyle(isSelected ? Color.accentColor : .primary)
			.background(
				RoundedRectangle(cornerRadius: 6, style: .continuous)
					.fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
			)
			.overlay(
				RoundedRectangle(cornerRadius: 6, style: .continuous)
					.strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1)
			)
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(isSelected ? .isSelected : [])
	}
}

struct CollectionSortColumn<SortValue: Hashable>: View {
	@Binding var sortSelection: SortValue
	let sortOptions: [CollectionSortOption<SortValue>]
	@Binding var sortReversed: Bool
	
	var body: some View {
		FilterColumn(title: "Sort") {
			VStack(alignment: .leading, spacing: 8) {
				Picker("Sort By", selection: $sortSelection) {
					ForEach(sortOptions) { option in
						Text(option.title).tag(option.value)
					}
				}
				.labelsHidden()
				.pickerStyle(.menu)
				.controlSize(.small)
				
				Picker("Order", selection: $sortReversed) {
					Text("Ascending").tag(false)
					Text("Descending").tag(true)
				}
				.labelsHidden()
				#if canImport(AppKit)
				.pickerStyle(.radioGroup)
				#endif
				.controlSize(.small)
			}
		}
	}
}

struct ReleaseEraFilterColumn: View {
	@Binding var releaseEra: ReleaseEra
	
	var body: some View {
		FilterColumn(title: "Released") {
			Picker("Released", selection: $releaseEra) {
				ForEach(ReleaseEra.allCases) { era in
					Text(era.title).tag(era)
				}
			}
			.labelsHidden()
			#if canImport(AppKit)
			.pickerStyle(.radioGroup)
			#endif
			.controlSize(.small)
		}
	}
}

struct AudioFormatFilterColumn: View {
	@Binding var audioFormats: Set<AudioFormatFilter>
	
	var body: some View {
		FilterColumn(title: "Audio") {
			VStack(alignment: .leading, spacing: 5) {
				ForEach(AudioFormatFilter.allCases) { format in
					let binding = Binding<Bool>(
						get: { audioFormats.contains(format) },
						set: { isOn in
							if isOn {
								audioFormats.insert(format)
							} else {
								audioFormats.remove(format)
							}
						}
					)
					Toggle(format.title, isOn: binding)
						#if canImport(AppKit)
						.toggleStyle(.checkbox)
						#endif
						.controlSize(.small)
				}
			}
		}
	}
}

struct ExplicitFilterChips: View {
	@Binding var explicit: ExplicitFilter
	
	var body: some View {
		Picker("Explicit", selection: $explicit) {
			ForEach(ExplicitFilter.allCases) { option in
				Text(option.title).tag(option)
			}
		}
		.labelsHidden()
		#if canImport(AppKit)
		.pickerStyle(.radioGroup)
		#endif
		.controlSize(.small)
	}
}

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
			VStack(alignment: .leading, spacing: 10) {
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
					Toggle("Offline Only", isOn: $filter.offlineOnly)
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
			VStack(alignment: .leading, spacing: 10) {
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
					Toggle("Offline Only", isOn: $filter.offlineOnly)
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
			VStack(alignment: .leading, spacing: 10) {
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
					Toggle("Offline Only", isOn: $filter.offlineOnly)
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
			VStack(alignment: .leading, spacing: 8) {
				ExplicitFilterChips(explicit: $filter.explicit)
				
				if showOfflineToggle {
					Toggle("Offline Only", isOn: $filter.offlineOnly)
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
