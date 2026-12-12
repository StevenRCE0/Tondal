//
//  AppDelegate.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 16.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

#if canImport(AppKit)
struct WindowAccessor: NSViewRepresentable {
	let onWindow: @MainActor (NSWindow) -> Void

	func makeNSView(context: Context) -> NSView {
		let view = NSView()
		DispatchQueue.main.async {
			if let window = view.window {
				onWindow(window)
			}
		}
		return view
	}

	func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class ObserverToken {
	var observer: NSObjectProtocol?
}

final class AppDelegate: NSObject, NSApplicationDelegate,
						 NSMenuItemValidation
{
	weak var appModel: TidalSwiftAppModel? {
		didSet {
			openPendingURLs()
		}
	}
	private var pendingURLs: [URL] = []
	private var shouldRestoreFullScreen = false

	func applicationWillFinishLaunching(_ notification: Notification) {
		NSWindow.allowsAutomaticWindowTabbing = false
		for name in [
			NSWindow.didUpdateNotification,
			NSWindow.willEnterFullScreenNotification,
		] {
			NotificationCenter.default.addObserver(
				forName: name,
				object: nil,
				queue: .main
			) { notification in
				guard let window = notification.object as? NSWindow else { return }
				MainActor.assumeIsolated {
					guard window.toolbar != nil else { return }
					FullScreenWindowDelegate.install(on: window)
				}
			}
		}
	}

	func application(
		_ app: NSApplication,
		willEncodeRestorableState coder: NSCoder
	) {
		let isFullScreen =
		app.windows.first { $0.toolbar != nil }?.styleMask.contains(
			.fullScreen
		) ?? false
		coder.encode(isFullScreen, forKey: "TidalSwift.wasFullScreen")
	}

	func application(
		_ app: NSApplication,
		didDecodeRestorableState coder: NSCoder
	) {
		shouldRestoreFullScreen = coder.decodeBool(
			forKey: "TidalSwift.wasFullScreen"
		)
	}

	@MainActor
	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		appModel?.prepareForTermination()
		return .terminateNow
	}

	func reenterFullScreenIfRestored(_ window: NSWindow) {
		if window.styleMask.contains(.fullScreen) {
			shouldRestoreFullScreen = false
			let exitObserver = ObserverToken()
			exitObserver.observer = NotificationCenter.default.addObserver(
				forName: NSWindow.didExitFullScreenNotification,
				object: window,
				queue: .main
			) { _ in
				MainActor.assumeIsolated {
					if let observer = exitObserver.observer {
						NotificationCenter.default.removeObserver(observer)
					}
					window.toggleFullScreen(nil)
				}
			}
			window.toggleFullScreen(nil)
			return
		}

		if shouldRestoreFullScreen {
			shouldRestoreFullScreen = false
			window.toggleFullScreen(nil)
		}
	}

	func application(_ application: NSApplication, open urls: [URL]) {
		pendingURLs += urls
		openPendingURLs()
	}

	private func openPendingURLs() {
		guard let appModel, !pendingURLs.isEmpty else { return }
		let urls = pendingURLs
		pendingURLs = []
		for url in urls {
			appModel.open(url)
		}
	}

	@objc func copy(_ sender: Any?) {
		guard let url = appModel?.focusedViewState?.currentShareUrl else { return }
		Pasteboard.copy(string: url.absoluteString)
	}

	@objc func paste(_ sender: Any?) {
		guard let link = Pasteboard.tidalLink() else { return }
		appModel?.focusedViewState?.open(link)
	}

	func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
		switch menuItem.action {
			case #selector(copy(_:)):
				appModel?.focusedViewState?.currentShareUrl != nil
			case #selector(paste(_:)):
				Pasteboard.tidalLink() != nil
			default:
				true
		}
	}

	func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
		guard let appModel else { return nil }
		let playbackInfo = appModel.player.playbackInfo
		let hasTrack = !appModel.player.queueInfo.queue.isEmpty
		let menu = NSMenu()
		menu.autoenablesItems = false

		if let track = appModel.player.queueInfo.currentItem {
			let nowPlaying = NSMenuItem(
				title: "\(track.title) – \(track.artists.formArtistString())",
				action: nil,
				keyEquivalent: ""
			)
			nowPlaying.isEnabled = false
			menu.addItem(nowPlaying)
			menu.addItem(.separator())
		}

		menu.addItem(
			dockItem(
				playbackInfo.playing ? "Pause" : "Play",
				action: #selector(dockTogglePlay),
				isEnabled: hasTrack
			)
		)
		menu.addItem(dockItem("Next", action: #selector(dockNext), isEnabled: hasTrack))
		menu.addItem(dockItem("Previous", action: #selector(dockPrevious), isEnabled: hasTrack))
		menu.addItem(.separator())

		let shuffle = dockItem("Shuffle", action: #selector(dockToggleShuffle))
		shuffle.state = playbackInfo.shuffle ? .on : .off
		menu.addItem(shuffle)
		let repeatMenu = NSMenu()
		repeatMenu.autoenablesItems = false
		for (title, repeatState) in [("Off", RepeatState.off), ("All", .all), ("Single", .single)] {
			let item = dockItem(title, action: #selector(dockSetRepeat(_:)))
			item.tag = repeatState.rawValue
			item.state = playbackInfo.repeatState == repeatState ? .on : .off
			repeatMenu.addItem(item)
		}
		let repeatItem = NSMenuItem(title: "Repeat", action: nil, keyEquivalent: "")
		repeatItem.submenu = repeatMenu
		menu.addItem(repeatItem)

		if hasTrack, let playingModel = appModel.playingBrowser, playingModel.library.isEditable, !playingModel.trackIsInLibrary {
			menu.addItem(.separator())
			menu.addItem(dockItem("Add to Library", action: #selector(dockAddToLibrary)))
		}
		return menu
	}

	private func dockItem(_ title: String, action: Selector, isEnabled: Bool = true) -> NSMenuItem {
		let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
		item.target = self
		item.isEnabled = isEnabled
		return item
	}

	@objc private func dockTogglePlay() {
		appModel?.togglePlay()
	}

	@objc private func dockNext() {
		appModel?.next()
	}

	@objc private func dockPrevious() {
		appModel?.previous()
	}

	@objc private func dockToggleShuffle() {
		appModel?.toggleShuffle()
	}

	@objc private func dockSetRepeat(_ sender: NSMenuItem) {
		guard let repeatState = RepeatState(rawValue: sender.tag) else { return }
		appModel?.setRepeatState(repeatState)
	}

	@objc private func dockAddToLibrary() {
		appModel?.playingBrowser?.addCurrentTrackToLibrary()
	}
}
#endif
