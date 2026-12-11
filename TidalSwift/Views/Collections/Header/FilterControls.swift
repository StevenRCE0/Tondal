//
//  FilterControls.swift
//  TidalSwift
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
		VStack(alignment: .leading, spacing: Filter.itemSpacing) {
			Text(title)
				.font(.system(size: 11, weight: .semibold))
				.foregroundStyle(.secondary)
				.textCase(.uppercase)
			content()
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

struct FilterChip: View {
	let title: String
	var systemImage: String? = nil
	let isSelected: Bool
	let action: () -> Void
	
	var body: some View {
		Button(action: action) {
			HStack(spacing: Inline.spacing) {
				if let systemImage {
					Image(systemName: systemImage)
						.font(.system(size: 10, weight: .medium))
				}
				Text(title)
					.font(.system(size: 11, weight: isSelected ? .medium : .regular))
			}
			.padding(.horizontal, Chip.horizontalPadding)
			.padding(.vertical, Chip.verticalPadding)
			.foregroundStyle(isSelected ? Color.accentColor : .primary)
			.background(
				RoundedRectangle(cornerRadius: Chip.cornerRadius, style: .continuous)
					.fill(isSelected ? Chip.selectedFill : Chip.fill)
			)
			.overlay(
				RoundedRectangle(cornerRadius: Chip.cornerRadius, style: .continuous)
					.strokeBorder(isSelected ? Chip.selectedStroke : .clear, lineWidth: 1)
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
			VStack(alignment: .leading, spacing: Filter.itemSpacing) {
				Picker("Sort By", selection: $sortSelection) {
					ForEach(sortOptions) { option in
						Text(option.title).tag(option.value)
					}
				}
				.labelsHidden()
				.pickerStyle(.menu)
				.controlSize(.small)
				.fixedSize()
				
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
	@Binding var audioFormats: Set<AudioFormat>
	
	var body: some View {
		FilterColumn(title: "Audio") {
			VStack(alignment: .leading, spacing: Filter.optionSpacing) {
				ForEach(AudioFormat.allCases) { format in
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
