//
//  PanelUnavailable.swift
//  TidalSwift
//

import SwiftUI

struct PanelUnavailable: View {
	let title: String
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	
	var body: some View {
		VStack(spacing: Panel.groupSpacing) {
			Text(title)
				.font(.system(size: 13))
				.foregroundStyle(.secondary)
			if viewState.stack.count > 1 {
				Button("Dismiss") {
					if columnID != nil {
						viewState.removeColumn(columnID)
					} else {
						viewState.pop()
					}
				}
				.buttonStyle(.plain)
				.font(.system(size: 12))
				.foregroundStyle(Color.accentColor)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}
