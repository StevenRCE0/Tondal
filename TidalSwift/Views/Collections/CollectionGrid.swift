//
//  CollectionGrid.swift
//  TidalSwift
//

import SwiftUI

extension EnvironmentValues {
	/// The cover size a `CollectionGrid` gives its items, so a row fills its width. Nil outside a grid.
	@Entry var gridItemSize: CGFloat? = nil
}

/// A grid of the grid items. It fits as many columns of the size the slider sets as it can, with gaps of
/// `spacing` between them, and grows the items so they fill the width.
///
/// The outer items' covers line up with the edges of the grid. Their padding, which their highlight fills,
/// reaches past them into the column's inset.
struct CollectionGrid<Content: View>: View {
	var rowSpacing: CGFloat? = nil
	var spacing: CGFloat = 6
	/// The arrow keys move through the items and open them, and Shift and Command select several
	var navigation: CollectionNavigation? = nil
	@ViewBuilder let content: () -> Content
	
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	/// Including the items' padding past the edges
	@State private var width: CGFloat = 0
	@State private var selection = CollectionSelection()
	
	/// The padding the grid items have around their cover for their highlight
	private static var itemPadding: CGFloat { 6 }
	
	private var columnCount: Int {
		let preferredWidth = CGFloat(gridItemSize) + 2 * Self.itemPadding
		return max(1, Int((width + spacing) / (preferredWidth + spacing)))
	}
	
	/// Wide enough for the columns to fill the width, rounded down so they never add up to more
	private var itemWidth: CGFloat {
		let count = CGFloat(columnCount)
		return max(2 * Self.itemPadding + 40, ((width - (count - 1) * spacing) / count).rounded(.down))
	}
	
	var body: some View {
		LazyVGrid(
			columns: Array(repeating: GridItem(.fixed(itemWidth), spacing: spacing, alignment: .top), count: columnCount),
			alignment: .leading,
			spacing: rowSpacing
		) {
			content()
		}
		.environment(\.gridItemSize, itemWidth - 2 * Self.itemPadding)
		// Without a minimum width the frame never gets narrower than the columns,
		// so the width would stay at the last one and the grid couldn't drop a column
		.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
		.onGeometryChange(for: CGFloat.self) { proxy in
			proxy.size.width
		} action: { newWidth in
			width = newWidth
		}
		.padding(-Self.itemPadding)
		.collectionNavigation(navigation, selection: selection, layout: .grid(columns: columnCount))
	}
}
