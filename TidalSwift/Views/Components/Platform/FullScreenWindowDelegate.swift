//
//  FullScreenWindowDelegate.swift
//  TidalSwift
//

#if canImport(AppKit)
import AppKit
import ObjectiveC
import OSLog

private let logger = Logger(category: "FullScreenWindowDelegate")

final class FullScreenWindowDelegate: NSObject, NSWindowDelegate {
	nonisolated(unsafe) private let original: NSWindowDelegate?
	
	private nonisolated(unsafe) static var associationKey: UInt8 = 0
	
	private init(original: NSWindowDelegate?) {
		self.original = original
	}
	
	static func install(on window: NSWindow) {
		guard !(window.delegate is FullScreenWindowDelegate) else {
			return
		}
		let delegate = FullScreenWindowDelegate(original: window.delegate)
		objc_setAssociatedObject(window, &associationKey, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
		window.delegate = delegate
		logger.info("Installed in front of \(String(describing: delegate.original))")
	}

	nonisolated override func responds(to selector: Selector!) -> Bool {
		super.responds(to: selector) || (original?.responds(to: selector) ?? false)
	}
	
	nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
		if original?.responds(to: selector) == true {
			return original
		}
		return super.forwardingTarget(for: selector)
	}

	func window(
		_ window: NSWindow,
		willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions
	) -> NSApplication.PresentationOptions {
		var options = original?.window?(window, willUseFullScreenPresentationOptions: proposedOptions) ?? proposedOptions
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
