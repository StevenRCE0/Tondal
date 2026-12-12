import SwiftUI

#if canImport(AppKit)
struct SidebarMaterial: NSViewRepresentable {
	func makeNSView(context: Context) -> NSVisualEffectView {
		let view = NSVisualEffectView()
		view.material = .sidebar
		view.blendingMode = .behindWindow
		view.state = .followsWindowActiveState
		return view
	}

	func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
#endif
