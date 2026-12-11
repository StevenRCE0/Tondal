//
//  WidgetShared.swift
//  TidalWidget
//

import AppKit
import Foundation
import notify

nonisolated enum WidgetShared {
	static let appGroup = Bundle.main.object(forInfoDictionaryKey: "TondalAppGroup") as? String
	
	static var defaults: UserDefaults? {
		appGroup.flatMap(UserDefaults.init(suiteName:))
	}
	
	static let randomAlbumKind = "org.rcex.TidalSwift.RandomAlbum"
	static let playPauseKind = "org.rcex.TidalSwift.PlayPause"
	static let randomAlbumControlKind = "org.rcex.TidalSwift.RandomAlbumControl"
	static let isPlayingKey = "IsPlaying"
	private static let albumsFileName = "LibraryAlbums.json"
	private static let playAlbumFileName = "PlayAlbumRequest"
	private static let appBundleIdentifier = "org.rcex.TidalSwift"
	
	struct AlbumSnapshot: Codable, Equatable {
		let id: Int
		let title: String
		let artist: String
		let coverUrl: URL?
	}
	
	enum ControlCommand: String {
		case play
		case pause
		case next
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
	
	static func url(forAlbum id: Int, plays: Bool = false) -> URL? {
		URL(string: "tondal://album/\(id)" + (plays ? "?play" : ""))
	}
	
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
	
	static func send(_ command: ControlCommand) {
		if isAppRunning {
			notify_post(command.notificationName)
		} else if command == .play, let url = URL(string: "tondal://play") {
			NSWorkspace.shared.open(url)
		}
	}
}
