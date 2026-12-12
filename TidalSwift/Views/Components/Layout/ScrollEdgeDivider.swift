import SwiftUI

struct ScrollEdgeDivider: ViewModifier {
	@State private var isScrolled = false

	func body(content: Content) -> some View {
		content
			.onScrollGeometryChange(for: Bool.self) { geometry in
				geometry.contentOffset.y + geometry.contentInsets.top > 0.5
			} action: { _, isScrolled in
				withAnimation(Hover.animation) {
					self.isScrolled = isScrolled
				}
			}
			.overlay(alignment: .top) {
				Divider()
					.opacity(isScrolled ? 1 : 0)
			}
	}
}

extension View {
	func scrollEdgeDivider() -> some View {
		modifier(ScrollEdgeDivider())
	}
}
