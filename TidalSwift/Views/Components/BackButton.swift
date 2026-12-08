//
//  BackButton.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 03.12.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import OSLog

private let logger = Logger(category: "BackButton")

struct BackButton: View {
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnIndex) private var columnIndex
	
	var body: some View {
		VStack {
			HStack {
				Button {
					logger.debug("Back")
					if let columnIndex, columnIndex > 0 {
						viewState.pop(toColumn: columnIndex - 1)
					} else {
						viewState.pop()
					}
				} label: {
					Image(systemName: "chevron.left")
				}
				.buttonStyle(.backButton)
				Spacer(minLength: 0)
				LoadingSpinner()
			}
			.padding(.horizontal)
			.frame(height: 40)
			Spacer(minLength: 0)
		}
	}
}

private extension PrimitiveButtonStyle where Self == BackButtonStyle {
	static var backButton: BackButtonStyle { .init() }
}

private struct BackButtonStyle: PrimitiveButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		Button(configuration)
			.buttonStyle(.plain)
			.font(.system(size: 15, weight: .medium))
			.foregroundStyle(.secondary)
			.contentShape(.rect)
	}
}
