//
//  WidgetBridge.swift
//  TidalSwift
//

import Foundation
import OSLog
import TidalSwiftLib
import WidgetKit
import notify

private let logger = Logger(category: "WidgetBridge")

/// What the app shares with the widget extension through their app group: the library's albums for the random album
/// widget, whose interval is its own setting under Edit Widget, and whether the player plays, for the Play/Pause control.
/// The controls reach the app back with Darwin notifications.
///
/// The extension has its own copy of these names and of `AlbumSnapshot` in `TidalWidget/WidgetShared.swift`,
/// as the two targets don't share sources. Change both together.
enum WidgetBridge {
	/// `<team ID>.org.rcex.TidalSwift`, from the Info.plist, which fills in the team the app is signed with
	static let appGroup = Bundle.main.object(forInfoDictionaryKey: "TondalAppGroup") as? String
	
	static var defaults: UserDefaults? {
		appGroup.flatMap(UserDefaults.init(suiteName:))
	}
	
	static let randomAlbumKind = "org.rcex.TidalSwift.RandomAlbum"
	static let playPauseKind = "org.rcex.TidalSwift.PlayPause"
	static let isPlayingKey = "IsPlaying"
	private static let albumsFileName = "LibraryAlbums.json"
	private static let playAlbumFileName = "PlayAlbumRequest"
	
	/// An album of the library, as the widget shows it
	struct AlbumSnapshot: Codable, Equatable {
		let id: Int
		let title: String
		let artist: String
		let coverUrl: URL?
	}
	
	/// What the controls ask the app to do
	enum ControlCommand: String, CaseIterable {
		case play
		case pause
		case next
		/// Plays the album a widget's Play button wrote to `PlayAlbumRequest`
		case playAlbum
		
		var notificationName: String {
			"org.rcex.TidalSwift.control.\(rawValue)"
		}
	}
	
	private static var publishedAlbumIds: [Int]?
	
	/// Writes the library's albums for the random album widget, and has it pick again if they changed
	static func publish(albums: [Album], session: Session) {
		let ids = albums.map(\.id)
		guard ids != publishedAlbumIds,
			  let appGroup,
			  let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
			return
		}
		let snapshots = albums.map { album in
			AlbumSnapshot(
				id: album.id,
				title: album.title,
				artist: album.artists?.formArtistString() ?? "",
				coverUrl: album.getCoverUrl(session: session, resolution: 320)
			)
		}
		// Small, and only written when the albums change
		do {
			let data = try JSONEncoder().encode(snapshots)
			// The system hands out the container's path before the folder exists
			try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
			try data.write(to: container.appending(path: albumsFileName), options: .atomic)
			publishedAlbumIds = ids
			WidgetCenter.shared.reloadTimelines(ofKind: randomAlbumKind)
		} catch {
			logger.error("Couldn't write the albums for the widget: \(error.localizedDescription, privacy: .public)")
		}
	}
	
	/// The album a widget's Play button asks for, taken so it plays once
	static func takePlayAlbumRequest() -> Int? {
		guard let appGroup,
			  let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
			return nil
		}
		let file = container.appending(path: playAlbumFileName)
		defer { try? FileManager.default.removeItem(at: file) }
		return (try? String(contentsOf: file, encoding: .utf8)).flatMap { Int($0) }
	}
	
	/// Has the widgets make their timelines anew
	static func reloadWidgets() {
		WidgetCenter.shared.reloadAllTimelines()
	}
	
	/// Shows the player's state in the Play/Pause control
	static func publish(isPlaying: Bool) {
		guard let defaults, defaults.bool(forKey: isPlayingKey) != isPlaying || defaults.object(forKey: isPlayingKey) == nil else {
			return
		}
		defaults.set(isPlaying, forKey: isPlayingKey)
		if #available(macOS 26.0, iOS 18.0, visionOS 26.0, *) {
			ControlCenter.shared.reloadControls(ofKind: playPauseKind)
		}
	}
	
	/// Runs `handle` for the commands the controls send, for as long as the app runs
	static func observeControls(_ handle: @escaping @MainActor (ControlCommand) -> Void) {
		for command in ControlCommand.allCases {
			var token: Int32 = 0
			notify_register_dispatch(command.notificationName, &token, .main) { _ in
				MainActor.assumeIsolated {
					handle(command)
				}
			}
		}
	}
	
	/// The view a `tondal://` link from the widget opens, like `tondal://album/123`, the album it plays,
	/// like `tondal://album/123?play`, or the command, like `tondal://play`
	enum Link {
		case tidal(TidalLink)
		case playAlbum(id: Int)
		case command(ControlCommand)
		
		init?(url: URL) {
			guard url.scheme?.lowercased() == "tondal" else { return nil }
			if let host = url.host(), let command = ControlCommand(rawValue: host.lowercased()) {
				self = .command(command)
				return
			}
			let plays = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "play" } ?? false
			if plays, url.host()?.lowercased() == "album", let id = url.pathComponents.last.flatMap(Int.init) {
				self = .playAlbum(id: id)
				return
			}
			// The rest is a Tidal link under the app's own scheme, which the official Tidal app doesn't claim
			var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
			components?.scheme = "tidal"
			guard let tidalUrl = components?.url, let link = TidalLink(url: tidalUrl) else { return nil }
			self = .tidal(link)
		}
	}
}
