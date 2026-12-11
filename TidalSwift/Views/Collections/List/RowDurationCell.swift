//
//  RowDurationCell.swift
//  TidalSwift
//

import SwiftUI

struct RowDurationCell: View {
	let duration: Int
	let isInLibrary: Bool
	let isHovered: Bool
	let add: () -> Void

	private var showsAddButton: Bool {
		isHovered && !isInLibrary
	}

	var body: some View {
		ZStack(alignment: .trailing) {
			Text(secondsToHoursMinutesSecondsString(seconds: duration))
				.font(.system(size: 12).monospacedDigit())
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize()
				.opacity(showsAddButton ? 0 : 1)
			if showsAddButton {
				Button(action: add) {
					Image(systemName: "plus")
						.foregroundStyle(Color.accentColor)
						.padding(.trailing, 4)
						.frame(maxHeight: .infinity)
						.contentShape(.rect)
				}
				.buttonStyle(.plain)
				.help("Add to Library")
				.accessibilityLabel("Add to Library")
				.transition(.opacity)
			}
		}
	}
}
