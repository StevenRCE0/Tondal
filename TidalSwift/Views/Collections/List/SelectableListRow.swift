//
//  SelectableListRow.swift
//  TidalSwift
//

import SwiftUI

extension View {
	func selectableListRow(
		key: String,
		selection: CollectionSelection,
		open: @escaping (_ scrollsToTarget: Bool) -> Void,
		play: @escaping () -> Void
	) -> some View {
		self
			.background {
				if selection.contains(key) {
					Rectangle()
						.fill(Selection.fill)
				}
			}
			.contentShape(.rect)
			.id(key)
			.onTapGesture(count: 2, perform: play)
			.onTapGesture(count: 1) {
				if case .open(let scrollsToTarget) = selection.click(key) {
					open(scrollsToTarget)
				}
			}
			.accessibilityAction { play() }
	}
}
