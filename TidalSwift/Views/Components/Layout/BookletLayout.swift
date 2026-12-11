//
//  BookletLayout.swift
//  TidalSwift
//

import SwiftUI

struct BookletLayout<Items: View, Info: View>: View {
	@ViewBuilder let items: () -> Items
	@ViewBuilder let info: (_ width: CGFloat) -> Info

	@State private var contentWidth: CGFloat = 1200

	var body: some View {
		let infoWidth = max(240, contentWidth * (0.2 / 0.8))
		let halfGap = Panel.contentSpacing // Intentional
		HStack(alignment: .top, spacing: 0) {
			items()
				.contentMargins(.leading, Column.contentInset, for: .scrollContent)
				.contentMargins(.trailing, halfGap, for: .scrollContent)
				.frame(maxWidth: .infinity, maxHeight: .infinity)

			ScrollView {
				info(infoWidth)
					.frame(width: infoWidth, alignment: .top)
					.columnContentPadding(horizontal: false)
			}
			.contentMargins(.leading, halfGap, for: .scrollContent)
			.contentMargins(.trailing, Column.contentInset, for: .scrollContent)
			.frame(width: infoWidth + halfGap + Column.contentInset)
			.frame(maxHeight: .infinity)
		}
		.onGeometryChange(for: CGFloat.self) { proxy in
			proxy.size.width
		} action: { newWidth in
			if abs(contentWidth - newWidth) > 1 {
				contentWidth = newWidth
			}
		}
	}
}
