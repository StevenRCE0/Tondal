import SwiftUI

extension View {
	func selectableListRow(
		key: String,
		selection: CollectionSelection,
		isEnabled: Bool = true,
		open: @escaping (_ scrollsToTarget: Bool) -> Void,
		play: @escaping () -> Void
	) -> some View {
		self
			.background {
				if isEnabled && selection.contains(key) {
					Rectangle()
						.fill(Selection.fill)
				}
			}
			.contentShape(.rect)
			.id(key)
			.onTapGesture(count: 2) {
				if isEnabled {
					play()
				}
			}
			.onTapGesture(count: 1) {
				if isEnabled, case .open(let scrollsToTarget) = selection.click(key) {
					open(scrollsToTarget)
				}
			}
			.accessibilityAction { play() }
	}
}
