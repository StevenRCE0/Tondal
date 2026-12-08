//
//  CollectionControlBar.swift
//  TidalSwift
//
//  Created by Antigravity on 08.12.26.
//

import SwiftUI

struct CollectionSortOption<Selection: Hashable>: Identifiable {
	let id = UUID()
	let title: String
	let value: Selection
}

/// Clean macOS-native top panel for collection views with a descriptive title,
/// expand/collapse disclosure arrow, and categorized multi-column filter & sort controls.
struct CollectionControlBar<TitleContent: View, TrailingContent: View, FilterColumns: View>: View {
	let subtitle: String?
	@Binding var filterText: String
	var searchPlaceholder: String = "Filter"
	var hasActiveFilters: Bool = false
	var showsGridSizeSlider: Bool = true
	var onResetFilters: (() -> Void)? = nil
	@ViewBuilder let titleContent: () -> TitleContent
	@ViewBuilder let trailingContent: () -> TrailingContent
	@ViewBuilder let filterColumns: () -> FilterColumns
	
	@State private var isExpanded = false
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@Environment(\.columnIndex) private var columnIndex
	@Environment(\.leadingTitlebarControlsEnd) private var titlebarControlsEnd
	
	private var headerLeadingPadding: CGFloat {
		HeaderTitleStack<EmptyView, EmptyView>.leadingPadding(columnIndex: columnIndex, titlebarControlsEnd: titlebarControlsEnd)
	}
	
	private var solidBackground: Color {
		#if canImport(AppKit)
		Color(nsColor: .windowBackgroundColor)
		#else
		Color(.systemBackground)
		#endif
	}
	
	var body: some View {
		VStack(spacing: 0) {
			headerRow
				.background(solidBackground)
			Divider()
		}
		// Hangs below the header over the content, so opening it doesn't move the content. Behind the header,
		// so it slides out from underneath it.
		.background(alignment: .top) {
			VStack(spacing: 0) {
				if isExpanded {
					VStack(spacing: 0) {
						expandedPanel
						Divider()
					}
					.background(solidBackground)
					.transition(.move(edge: .top))
				}
			}
			// Pushed down by the header and its divider, so the panel's top sits on the header's bottom.
			// Alignment guides didn't hold here. The empty padding doesn't take the header's clicks.
			.padding(.top, ColumnLayout.headerHeight + 1)
		}
		// Above the content after it in the column, which would otherwise be drawn over the panel
		.zIndex(1)
	}
	
	private var headerRow: some View {
		HStack(spacing: 12) {
			HeaderTitleStack {
				titleContent()
			} subtitle: {
				if let subtitle, !subtitle.isEmpty {
					Text(subtitle)
						.font(.system(size: 12))
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
			}
			.frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
			
			HStack(spacing: 8) {
				trailingContent()
				
				if !isExpanded && hasActiveFilters, let onResetFilters {
					Button("Reset", action: onResetFilters)
						.buttonStyle(.plain)
						.foregroundStyle(.secondary)
						.font(.system(size: 12))
						.lineLimit(1)
						.fixedSize(horizontal: true, vertical: false)
						.help("Clear all active filters")
				}
				
				expandButton
			}
			// Header buttons are secondary, also the ones that don't set a colour themselves
			.foregroundStyle(.secondary)
		}
		.padding(.leading, headerLeadingPadding)
		.padding(.trailing, ColumnLayout.contentInset)
		.frame(height: ColumnLayout.headerHeight)
	}
	
	private var expandButton: some View {
		Button {
			withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
				isExpanded.toggle()
			}
		} label: {
			HStack(spacing: 4) {
				Text("Filter")
					.font(.system(size: 12))
				Image(systemName: "chevron.down")
					.font(.system(size: 10, weight: .medium))
					.rotationEffect(.degrees(isExpanded ? 180 : 0))
			}
			.foregroundStyle(.secondary)
			.lineLimit(1)
			.fixedSize(horizontal: true, vertical: false)
			.padding(.vertical, 4)
			.contentShape(.rect)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(isExpanded ? "Hide filters and sort options" : "Show filters and sort options")
		.help(isExpanded ? "Hide filters and sort options" : "Show filters and sort options")
	}
	
	private var expandedPanel: some View {
		VStack(alignment: .leading, spacing: 14) {
			HStack(spacing: 12) {
				filterField
				
				Spacer(minLength: 12)
				
				if showsGridSizeSlider {
					HStack(spacing: 6) {
						Image(systemName: "square.grid.2x2")
							.font(.system(size: 11))
							.foregroundStyle(.secondary)
						Slider(value: $gridItemSize, in: 120...260, step: 5)
							.controlSize(.small)
							.frame(width: 110)
							.help("Adjust grid item size")
					}
				}
				
				if let onResetFilters {
					Button("Reset Filters", action: onResetFilters)
						.buttonStyle(.plain)
						.font(.system(size: 12))
						.foregroundStyle(hasActiveFilters ? Color.accentColor : .secondary)
						.disabled(!hasActiveFilters)
				}
			}
			
			// The columns share the width evenly instead of scrolling
			HStack(alignment: .top, spacing: 24) {
				filterColumns()
			}
		}
		.padding(.horizontal, ColumnLayout.contentInset)
		.padding(.vertical, 14)
	}
	
	private var filterField: some View {
		HStack(spacing: 6) {
			Image(systemName: "magnifyingglass")
				.font(.system(size: 11))
				.foregroundStyle(.secondary)
			TextField(searchPlaceholder, text: $filterText)
				.textFieldStyle(.plain)
				.font(.system(size: 12))
			if !filterText.isEmpty {
				Button {
					filterText = ""
				} label: {
					Image(systemName: "xmark.circle.fill")
						.font(.system(size: 11))
						.foregroundStyle(.secondary)
				}
				.buttonStyle(.plain)
				.accessibilityLabel("Clear filter")
			}
		}
		.padding(.horizontal, 8)
		.padding(.vertical, 5)
		.frame(maxWidth: 320)
		.background(
			RoundedRectangle(cornerRadius: 6, style: .continuous)
				.fill(Color.primary.opacity(0.06))
		)
	}
}

/// Unified top header bar matching `CollectionControlBar`'s collapsed header.
struct ColumnHeaderBar<TitleContent: View, SubtitleContent: View, TrailingContent: View>: View {
	@ViewBuilder let titleContent: () -> TitleContent
	@ViewBuilder let subtitleContent: () -> SubtitleContent
	@ViewBuilder let trailingContent: () -> TrailingContent
	
	@Environment(\.columnIndex) private var columnIndex
	@Environment(\.leadingTitlebarControlsEnd) private var titlebarControlsEnd
	
	private var headerLeadingPadding: CGFloat {
		HeaderTitleStack<EmptyView, EmptyView>.leadingPadding(columnIndex: columnIndex, titlebarControlsEnd: titlebarControlsEnd)
	}
	
	private var solidBackground: Color {
		#if canImport(AppKit)
		Color(nsColor: .windowBackgroundColor)
		#else
		Color(.systemBackground)
		#endif
	}
	
	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 12) {
				HeaderTitleStack {
					titleContent()
				} subtitle: {
					subtitleContent()
				}
				.frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
				
				HStack(spacing: 12) {
					trailingContent()
				}
				// Header buttons are secondary, also the ones that don't set a colour themselves
				.foregroundStyle(.secondary)
			}
			.padding(.leading, headerLeadingPadding)
			.padding(.trailing, ColumnLayout.contentInset)
			.frame(height: ColumnLayout.headerHeight)
			.background(solidBackground)
			
			Divider()
		}
	}
}

/// Compact overflow menu button used in header bars when horizontal space is constrained.
struct HeaderMoreMenu<Content: View>: View {
	@ViewBuilder let content: () -> Content
	
	var body: some View {
		Menu {
			content()
		} label: {
			Label("More", systemImage: "ellipsis.circle")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
		}
		// The borderless button style draws a native pop-up button, which ignores the label's secondary colour
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize(horizontal: true, vertical: false)
		.help("More actions")
	}
}

struct ColumnSubtitleText: View {
	let text: String?
	
	var body: some View {
		if let text, !text.isEmpty {
			Text(text)
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.lineLimit(1)
		}
	}
}

extension ColumnHeaderBar where TitleContent == CollectionTitleText, SubtitleContent == ColumnSubtitleText, TrailingContent == EmptyView {
	init(title: String, subtitle: String? = nil) {
		self.titleContent = {
			CollectionTitleText(title: title)
		}
		self.subtitleContent = {
			ColumnSubtitleText(text: subtitle)
		}
		self.trailingContent = { EmptyView() }
	}
}

extension ColumnHeaderBar where TitleContent == CollectionTitleText, SubtitleContent == ColumnSubtitleText {
	init(
		title: String,
		subtitle: String? = nil,
		@ViewBuilder trailingContent: @escaping () -> TrailingContent
	) {
		self.titleContent = {
			CollectionTitleText(title: title)
		}
		self.subtitleContent = {
			ColumnSubtitleText(text: subtitle)
		}
		self.trailingContent = trailingContent
	}
}

extension ColumnHeaderBar where TitleContent == CollectionTitleText {
	init(
		title: String,
		@ViewBuilder subtitleContent: @escaping () -> SubtitleContent,
		@ViewBuilder trailingContent: @escaping () -> TrailingContent
	) {
		self.titleContent = {
			CollectionTitleText(title: title)
		}
		self.subtitleContent = subtitleContent
		self.trailingContent = trailingContent
	}
}

struct CollectionTitleText: View {
	let title: String
	var summaryDescription: String = ""
	
	var body: some View {
		// The header keeps its height, so a long name wraps into the space the subtitle leaves,
		// in the largest size that fits there, and only the smallest one truncates
		ViewThatFits(in: .horizontal) {
			text(size: 20)
				.lineLimit(1)
			ViewThatFits(in: .vertical) {
				wrapped(size: 17)
				wrapped(size: 15)
				wrapped(size: 14)
				wrapped(size: 13)
				wrapped(size: 12)
				// The smallest size truncates what still doesn't fit
				text(size: 11)
			}
		}
		.truncationMode(.tail)
		.help(summaryDescription.isEmpty ? title : "\(title) \(summaryDescription)")
	}
	
	private func wrapped(size: CGFloat) -> some View {
		text(size: size)
			.fixedSize(horizontal: false, vertical: true)
	}
	
	private func text(size: CGFloat) -> Text {
		let titleText = Text(title)
			.font(.serifHeading(size: size, weight: .semibold))
			.foregroundStyle(.primary)
		guard !summaryDescription.isEmpty else {
			return titleText
		}
		return titleText
			+ Text(" \(summaryDescription)")
			.font(.system(size: size * 0.8, weight: .regular))
			.foregroundStyle(.secondary)
	}
}

/// Shared measures of the detail columns
enum ColumnLayout {
	/// Height of a column's header bar, above its content
	static let headerHeight: CGFloat = 72
	/// Space between a column's edges, or its header bar, and the content
	static let contentInset: CGFloat = 16
}

extension View {
	/// Puts column content 16 pt from the column's edges and from its header bar above it.
	/// Pass `horizontal: false` where the sides are padded once for several scroll views.
	func columnContentPadding(horizontal: Bool = true) -> some View {
		self
			.padding(.horizontal, horizontal ? ColumnLayout.contentInset : 0)
			.padding(.vertical, ColumnLayout.contentInset)
	}
}

extension EnvironmentValues {
	/// Where the window buttons and the toolbar items next to them end, from the detail area's leading edge,
	/// while the sidebar is hidden and they lie over the first column. Zero otherwise.
	@Entry var leadingTitlebarControlsEnd: CGFloat = 0
}

/// Title and subtitle of a header bar. The bar keeps its height, so the title gets what the subtitle leaves.
private struct HeaderTitleStack<Title: View, Subtitle: View>: View {
	/// The first column's header lies under the window's title bar once the sidebar is hidden,
	/// so its content starts the usual inset after the window buttons and toolbar items there
	static func leadingPadding(columnIndex: Int?, titlebarControlsEnd: CGFloat) -> CGFloat {
		if columnIndex == 0 && titlebarControlsEnd > 0 {
			return titlebarControlsEnd + ColumnLayout.contentInset
		}
		return ColumnLayout.contentInset
	}
	
	private static var verticalPadding: CGFloat { 4 }
	/// How far the subtitle sits above the even padding, taken from the space above the title
	private static var subtitleLift: CGFloat { 4 }
	private static var spacing: CGFloat { 0 }
	
	@ViewBuilder let title: () -> Title
	@ViewBuilder let subtitle: () -> Subtitle
	
	@State private var subtitleHeight: CGFloat = 0
	
	var body: some View {
		VStack(alignment: .leading, spacing: subtitleHeight > 0 ? Self.spacing : 0) {
			// The subtitle keeps its place at the bottom, and the title centers in the space above it
			HStack(spacing: 8) {
				title()
			}
			.frame(maxHeight: titleHeight, alignment: .leading)
			// A container, so an empty subtitle measures as zero too
			VStack(alignment: .leading, spacing: 0) {
				subtitle()
			}
			.onGeometryChange(for: CGFloat.self) { proxy in
				proxy.size.height.rounded()
			} action: { height in
				subtitleHeight = height
			}
		}
		.padding(.top, Self.verticalPadding)
		.padding(.bottom, bottomPadding)
	}
	
	private var hasSubtitle: Bool {
		subtitleHeight > 0
	}
	
	private var bottomPadding: CGFloat {
		hasSubtitle ? Self.verticalPadding + Self.subtitleLift : Self.verticalPadding
	}
	
	private var titleHeight: CGFloat {
		let gap = hasSubtitle ? Self.spacing : 0
		return ColumnLayout.headerHeight - Self.verticalPadding - bottomPadding - subtitleHeight - gap
	}
}

extension CollectionControlBar where TitleContent == CollectionTitleText, TrailingContent == EmptyView {
	init(
		title: String,
		summaryDescription: String = "",
		subtitle: String?,
		filterText: Binding<String>,
		searchPlaceholder: String = "Filter",
		hasActiveFilters: Bool = false,
		showsGridSizeSlider: Bool = true,
		onResetFilters: (() -> Void)? = nil,
		@ViewBuilder filterColumns: @escaping () -> FilterColumns
	) {
		self.subtitle = subtitle
		self._filterText = filterText
		self.searchPlaceholder = searchPlaceholder
		self.hasActiveFilters = hasActiveFilters
		self.showsGridSizeSlider = showsGridSizeSlider
		self.onResetFilters = onResetFilters
		self.titleContent = {
			CollectionTitleText(title: title, summaryDescription: summaryDescription)
		}
		self.trailingContent = { EmptyView() }
		self.filterColumns = filterColumns
	}
}

extension CollectionControlBar where TitleContent == CollectionTitleText {
	init(
		title: String,
		summaryDescription: String = "",
		subtitle: String?,
		filterText: Binding<String>,
		searchPlaceholder: String = "Filter",
		hasActiveFilters: Bool = false,
		showsGridSizeSlider: Bool = true,
		onResetFilters: (() -> Void)? = nil,
		@ViewBuilder trailingContent: @escaping () -> TrailingContent,
		@ViewBuilder filterColumns: @escaping () -> FilterColumns
	) {
		self.subtitle = subtitle
		self._filterText = filterText
		self.searchPlaceholder = searchPlaceholder
		self.hasActiveFilters = hasActiveFilters
		self.showsGridSizeSlider = showsGridSizeSlider
		self.onResetFilters = onResetFilters
		self.titleContent = {
			CollectionTitleText(title: title, summaryDescription: summaryDescription)
		}
		self.trailingContent = trailingContent
		self.filterColumns = filterColumns
	}
}
