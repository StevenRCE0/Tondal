//
//  WindowChrome.swift
//  TidalSwift
//

import OSLog
import SwiftUI

#if canImport(AppKit)
import AppKit
#endif

private let logger = Logger(category: "WindowChrome")

extension View {
	func tracksTitlebarControls(columnVisibility: NavigationSplitViewVisibility, end: Binding<CGFloat>) -> some View {
		#if canImport(AppKit)
		modifier(TitlebarControlsTracking(columnVisibility: columnVisibility, end: end))
		#else
		self
		#endif
	}
	
	func popsColumnOnEscape() -> some View {
		modifier(EscapePopsColumn())
	}
}

#if canImport(AppKit)
private struct TitlebarControlsTracking: ViewModifier {
	let columnVisibility: NavigationSplitViewVisibility
	@Binding var end: CGFloat
	
	@Environment(ViewState.self) private var viewState
	@State private var window: NSWindow?
	@State private var isFullScreen = false
	@State private var measureTask: Task<Void, Never>?
	
	func body(content: Content) -> some View {
		content
			.background {
				WindowReader { newWindow in
					window = newWindow
				}
			}
			.onChange(of: columnVisibility) { _, _ in measure() }
			.onChange(of: viewState.canSnapBack) { _, _ in measure() }
			.onChange(of: isFullScreen) { _, _ in measure() }
			.task(id: window.map(ObjectIdentifier.init)) {
				measure()
				await remeasure(on: NSWindow.didResizeNotification)
			}
			.task(id: window.map(ObjectIdentifier.init)) {
				await remeasure(on: NSWindow.didEnterFullScreenNotification)
			}
			.task(id: window.map(ObjectIdentifier.init)) {
				isFullScreen = window?.styleMask.contains(.fullScreen) ?? false
				await follow(NSWindow.willEnterFullScreenNotification, isFullScreen: true)
			}
			.task(id: window.map(ObjectIdentifier.init)) {
				await follow(NSWindow.willExitFullScreenNotification, isFullScreen: false)
			}
			.task(id: window.map(ObjectIdentifier.init)) {
				await remeasure(on: NSWindow.didExitFullScreenNotification)
			}
	}
	
	private func follow(_ name: Notification.Name, isFullScreen fullScreen: Bool) async {
		for await notification in NotificationCenter.default.notifications(named: name) {
			if (notification.object as? NSWindow) === window {
				isFullScreen = fullScreen
			}
		}
	}
	
	private func remeasure(on name: Notification.Name) async {
		for await notification in NotificationCenter.default.notifications(named: name) {
			if (notification.object as? NSWindow) === window {
				measure()
			}
		}
	}
	
	private func measure() {
		if let window {
			FullScreenWindowDelegate.install(on: window)
		}
		measureTask?.cancel()
		measureTask = Task {
			var lastEnd: CGFloat?
			for _ in 0..<10 {
				try? await Task.sleep(for: .milliseconds(100))
				guard !Task.isCancelled else { return }
				let overlapsHeader = columnVisibility == .detailOnly && !isFullScreen
				let newEnd = overlapsHeader ? (window?.leadingTitlebarControlsEnd ?? 0) : 0
				if let lastEnd, abs(newEnd - lastEnd) < 0.5 {
					break
				}
				lastEnd = newEnd
			}
			guard let lastEnd, abs(lastEnd - end) >= 1 else { return }
			logger.info("Title bar controls end at \(lastEnd)")
			withAnimation(Column.animation) {
				end = lastEnd
			}
		}
	}
}
#endif

private struct EscapePopsColumn: ViewModifier {
	@Environment(ViewState.self) private var viewState
	#if canImport(AppKit)
	@State private var monitor: Any?
	#endif
	
	func body(content: Content) -> some View {
		#if canImport(AppKit)
		content
			.onAppear(perform: install)
			.onDisappear(perform: remove)
		#else
		content
			.onKeyPress(.escape) {
				guard viewState.stack.count > 1 else { return .ignored }
				viewState.pop()
				return .handled
			}
		#endif
	}
	
	#if canImport(AppKit)
	private func install() {
		guard monitor == nil else { return }
		monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
			guard event.keyCode == 53,
				  event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
				  event.window == viewState.window || (viewState.window == nil && event.window == NSApp.keyWindow),
				  event.window?.attachedSheet == nil,
				  viewState.stack.count > 1
			else {
				return event
			}
			Task { @MainActor in
				viewState.pop()
			}
			return nil
		}
	}
	
	private func remove() {
		if let monitor {
			NSEvent.removeMonitor(monitor)
			self.monitor = nil
		}
	}
	#endif
}
