import SwiftUI

struct FixedSidebarLayout<SidebarContent: View, DetailContent: View>: View {
	var sidebarWidth: CGFloat = 240
	var detailMinWidth: CGFloat = 520
	@ViewBuilder let sidebar: SidebarContent
	@ViewBuilder let detail: DetailContent

	var body: some View {
		HStack(spacing: 0) {
			sidebar
				.frame(width: sidebarWidth)
				.background {
					#if canImport(AppKit)
					SidebarMaterial()
						.ignoresSafeArea()
					#endif
				}
			Divider()
				.ignoresSafeArea()
			detail
				.frame(minWidth: detailMinWidth, maxWidth: .infinity, maxHeight: .infinity)
				.background(detailBackground)
				#if os(macOS)
				.ignoresSafeArea(.container, edges: .top)
				#endif
		}
		#if os(macOS)
		.toolbar(removing: .title)
		.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
		#endif
	}

	private var detailBackground: Color {
		#if canImport(AppKit)
		Color(nsColor: .textBackgroundColor)
		#else
		Color(.systemBackground)
		#endif
	}
}
