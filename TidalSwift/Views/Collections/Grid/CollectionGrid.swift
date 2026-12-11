//
//  CollectionGrid.swift
//  TidalSwift
//

import SwiftUI

extension EnvironmentValues {
	@Entry var gridItemSize: CGFloat? = nil
}

struct CollectionGrid<Content: View>: View {
	var rowSpacing: CGFloat? = nil
	var spacing: CGFloat = 6
	var items: CollectionItems? = nil
	@ViewBuilder let content: () -> Content
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	@State private var width: CGFloat = 0
	@State private var selection = CollectionSelection()
	
	private static var itemPadding: CGFloat { Tile.padding }
	
	private var columnCount: Int {
		let preferredWidth = CGFloat(gridItemSize) + 2 * Self.itemPadding
		return max(1, Int((width + spacing) / (preferredWidth + spacing)))
	}
	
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
		.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
		.onGeometryChange(for: CGFloat.self) { proxy in
			proxy.size.width
		} action: { newWidth in
			width = newWidth
		}
		.padding(-Self.itemPadding)
		.collectionNavigation(items?.navigation(in: viewState, from: columnID), selection: selection, layout: .grid(columns: columnCount))
	}
}
