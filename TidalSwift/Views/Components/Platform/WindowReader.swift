//
//  WindowReader.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.10.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI

#if canImport(AppKit)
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
	var leadingTitlebarControlsEnd: CGFloat {
		guard let zoomButton = standardWindowButton(.zoomButton),
			  !zoomButton.isHidden,
			  let titlebarContainer = zoomButton.superview?.superview else {
			return 0
		}
		var end = zoomButton.convert(zoomButton.bounds, to: nil).maxX
		let middle = frame.width / 2
		func visit(_ view: NSView) {
			for subview in view.subviews where !subview.isHidden && subview.alphaValue > 0 {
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
