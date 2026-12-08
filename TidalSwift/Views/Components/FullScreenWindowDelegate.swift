//
//  FullScreenWindowDelegate.swift
//  TidalSwift
//

#if canImport(AppKit)
import AppKit
import ObjectiveC
import OSLog

private let logger = Logger(category: "FullScreenWindowDelegate")

/// Stands in for SwiftUI's window delegate, forwarding everything to it, so the window always enters full screen
/// with a toolbar that hides until hovered.
///
/// SwiftUI only hands AppKit that option once its view hierarchy set it up, which a window AppKit restores into
/// full screen at launch gets to before. Its toolbar would stay then, covering the content.
final class FullScreenWindowDelegate: NSObject, NSWindowDelegate {
	/// SwiftUI's delegate, kept alive here, as the window only holds its delegate weakly
	nonisolated(unsafe) private let original: NSWindowDelegate?
	
	private nonisolated(unsafe) static var associationKey: UInt8 = 0
	
	private init(original: NSWindowDelegate?) {
		self.original = original
	}
	
	/// Puts the delegate between the window and its current one, once
	static func install(on window: NSWindow) {
		guard !(window.delegate is FullScreenWindowDelegate) else {
			return
		}
		let delegate = FullScreenWindowDelegate(original: window.delegate)
		// The window holds its delegate weakly, so the window keeps it alive this way
		objc_setAssociatedObject(window, &associationKey, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
		window.delegate = delegate
		logger.info("Installed in front of \(String(describing: delegate.original))")
	}
	
	// MARK: Forwarding
	
	nonisolated override func responds(to selector: Selector!) -> Bool {
		super.responds(to: selector) || (original?.responds(to: selector) ?? false)
	}
	
	nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
		if original?.responds(to: selector) == true {
			return original
		}
		return super.forwardingTarget(for: selector)
	}
	
	// MARK: Full Screen
	
	func window(
		_ window: NSWindow,
		willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions
	) -> NSApplication.PresentationOptions {
		var options = original?.window?(window, willUseFullScreenPresentationOptions: proposedOptions) ?? proposedOptions
		// AppKit only takes hiding the toolbar along with full screen and a menu bar that hides
		options.insert(.fullScreen)
		if !options.contains(.hideMenuBar) {
			options.insert(.autoHideMenuBar)
		}
		options.insert(.autoHideToolbar)
		logger.info("Full screen options \(options.rawValue)")
		return options
	}
}
#endif
