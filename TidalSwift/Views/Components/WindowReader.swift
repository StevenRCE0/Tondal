//
//  WindowReader.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.10.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI

#if canImport(AppKit)
/// Reports the window the view is placed in, as SwiftUI doesn't expose it
struct WindowReader: NSViewRepresentable {
	let onWindow: (NSWindow?) -> Void
	
	func makeNSView(context: Context) -> WindowReaderView {
		let view = WindowReaderView()
		view.onWindow = onWindow
		return view
	}
	
	func updateNSView(_ nsView: WindowReaderView, context: Context) {
		nsView.onWindow = onWindow
	}
	
	final class WindowReaderView: NSView {
		var onWindow: ((NSWindow?) -> Void)?
		
		override func viewDidMoveToWindow() {
			super.viewDidMoveToWindow()
			onWindow?(window)
		}
	}
}

extension NSWindow {
	/// Where the controls at the leading end of the title bar end, in points from the window's leading edge:
	/// the window buttons and the toolbar items next to them, like the sidebar toggle. Zero without a title bar.
	var leadingTitlebarControlsEnd: CGFloat {
		guard let zoomButton = standardWindowButton(.zoomButton),
			  !zoomButton.isHidden,
			  let titlebarContainer = zoomButton.superview?.superview else {
			return 0
		}
		var end = zoomButton.convert(zoomButton.bounds, to: nil).maxX
		// Items in the trailing half belong to the other end of the toolbar
		let middle = frame.width / 2
		func visit(_ view: NSView) {
			for subview in view.subviews where !subview.isHidden && subview.alphaValue > 0 {
				// AppKit wraps each toolbar item, SwiftUI ones included, in a view of a private class with this in its name
				let isToolbarItem = String(describing: type(of: subview)).contains("ToolbarItem")
				if isToolbarItem || subview is NSControl {
					let rect = subview.convert(subview.bounds, to: nil)
					if rect.width > 0, rect.minX < middle {
						end = max(end, rect.maxX)
					}
				} else {
					visit(subview)
				}
			}
		}
		visit(titlebarContainer)
		return end.rounded(.up)
	}
}
#endif
