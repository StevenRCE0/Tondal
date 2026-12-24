import SwiftUI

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

struct CollectionSortColumn<SortValue: CollectionSorting>: View {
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
				.disabled(!sortSelection.isDirectional)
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
