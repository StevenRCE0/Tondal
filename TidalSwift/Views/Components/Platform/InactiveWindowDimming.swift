import SwiftUI

extension View {
	func dimsInInactiveWindow() -> some View {
		modifier(InactiveWindowDimming())
	}
}

private struct InactiveWindowDimming: ViewModifier {
	@Environment(\.appearsActive) private var appearsActive
	
	func body(content: Content) -> some View {
		content
			.opacity(appearsActive ? 1 : InactiveWindow.contentOpacity)
	}
}
