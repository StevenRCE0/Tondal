//
//  WidgetShared.swift
//  TidalWidget
//

import AppKit
import Foundation
import notify

/// What the extension shares with the app through their app group. The app's side is `WidgetBridge` in
/// `TidalSwift/Services/WidgetBridge.swift`, as the two targets don't share sources. Change both together.
/// It holds no state, so the intents and providers, which don't run on the main actor, use it directly.
nonisolated enum WidgetShared {
	/// `<team ID>.org.rcex.TidalSwift`, from the Info.plist, which fills in the team the extension is signed with
	static let appGroup = Bundle.main.object(forInfoDictionaryKey: "TondalAppGroup") as? String
	
	static var defaults: UserDefaults? {
		appGroup.flatMap(UserDefaults.init(suiteName:))
	}
	
	static let randomAlbumKind = "org.rcex.TidalSwift.RandomAlbum"
	static let playPauseKind = "org.rcex.TidalSwift.PlayPause"
	static let randomAlbumControlKind = "org.rcex.TidalSwift.RandomAlbumControl"
	static let isPlayingKey = "IsPlaying"
	private static let albumsFileName = "LibraryAlbums.json"
	/// The album a widget's Play button asks for, as a Darwin notification carries no data
	private static let playAlbumFileName = "PlayAlbumRequest"
	private static let appBundleIdentifier = "org.rcex.TidalSwift"
	
	/// An album of the library, as the app writes it
	struct AlbumSnapshot: Codable, Equatable {
		let id: Int
		let title: String
		let artist: String
		let coverUrl: URL?
	}
	
	/// What the controls ask the app to do
	enum ControlCommand: String {
		case play
		case pause
		case next
		/// Plays the album in `PlayAlbumRequest`
		case playAlbum
		
		var notificationName: String {
			"org.rcex.TidalSwift.control.\(rawValue)"
		}
	}
	
	static var albums: [AlbumSnapshot] {
		guard let appGroup,
			  let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
			  let data = try? Data(contentsOf: container.appending(path: albumsFileName)) else {
			return []
		}
		return (try? JSONDecoder().decode([AlbumSnapshot].self, from: data)) ?? []
	}
	
	static var isPlaying: Bool {
		defaults?.bool(forKey: isPlayingKey) ?? false
	}
	
	/// Opens the album in the app, and plays it with `plays`
	static func url(forAlbum id: Int, plays: Bool = false) -> URL? {
		URL(string: "tondal://album/\(id)" + (plays ? "?play" : ""))
	}
	
	/// Plays the album in the running app, without bringing it forward, or launches the app to play it
	static func play(albumId: Int) {
		guard isAppRunning else {
			if let url = url(forAlbum: albumId, plays: true) {
				NSWorkspace.shared.open(url)
			}
			return
		}
		guard let appGroup,
			  let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
			  (try? Data(String(albumId).utf8).write(to: container.appending(path: playAlbumFileName), options: .atomic)) != nil else {
			return
		}
		notify_post(ControlCommand.playAlbum.notificationName)
	}
	
	private static var isAppRunning: Bool {
		!NSRunningApplication.runningApplications(withBundleIdentifier: appBundleIdentifier).isEmpty
	}
	
	/// Sends the command to the running app. Playing launches the app when it doesn't run, the others then do nothing.
	static func send(_ command: ControlCommand) {
		if isAppRunning {
			notify_post(command.notificationName)
		} else if command == .play, let url = URL(string: "tondal://play") {
			NSWorkspace.shared.open(url)
		}
	}
}
