import Foundation
import OSLog
import TidalSwiftLib
import WidgetKit
import notify

private let logger = Logger(category: "WidgetBridge")

/// What the app shares with the widget extension through their app group: the accounts and each one's library albums for the
/// random album widget, whose account and interval are its settings under Edit Widget, and whether the player plays, for the
/// Play/Pause control. The controls reach the app back with Darwin notifications.
///
/// The extension has its own copy of these names and of `AlbumSnapshot` in `TidalWidget/WidgetShared.swift`,
/// as the two targets don't share sources. Change both together.
enum WidgetBridge {
	/// `$(TeamIdentifierPrefix)org.rcex.TidalSwift`, from the Info.plist, the same for the app and the widget extension
	static let appGroup = Bundle.main.object(forInfoDictionaryKey: "TondalAppGroup") as? String
	
	static var defaults: UserDefaults? {
		appGroup.flatMap(UserDefaults.init(suiteName:))
	}
	
	static let randomAlbumKind = "org.rcex.TidalSwift.RandomAlbum"
	static let playPauseKind = "org.rcex.TidalSwift.PlayPause"
	static let isPlayingKey = "IsPlaying"
	private static let accountsFileName = "Accounts.json"
	private static let playAlbumFileName = "PlayAlbumRequest"
	
	private static func albumsFileName(for accountID: StreamingAccount.ID) -> String {
		"LibraryAlbums-\(accountID.uuidString).json"
	}
	
	/// An account, as the widget offers it
	struct AccountSnapshot: Codable, Equatable {
		let id: UUID
		let name: String
	}
	
	/// An album a widget's Play button asks for, and the account it showed it for
	struct PlayAlbumRequest: Codable {
		let albumID: Int
		let accountID: UUID?
	}
	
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
	
	private static var publishedAlbumIds: [StreamingAccount.ID: [Int]] = [:]
	private static var publishedAccounts: [AccountSnapshot]?
	
	private static var container: URL? {
		appGroup.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
	}
	
	/// Writes the accounts the widget offers, and removes the albums of accounts that are gone
	static func publish(accounts: [StreamingAccount]) {
		let snapshots = accounts.map { AccountSnapshot(id: $0.id, name: $0.displayName) }
		guard snapshots != publishedAccounts, let container else { return }
		do {
			try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
			try JSONEncoder().encode(snapshots).write(to: container.appending(path: accountsFileName), options: .atomic)
			publishedAccounts = snapshots
			let current = Set(snapshots.map { albumsFileName(for: $0.id) })
			let files = (try? FileManager.default.contentsOfDirectory(atPath: container.path(percentEncoded: false))) ?? []
			for file in files where file.hasPrefix("LibraryAlbums") && !current.contains(file) {
				try? FileManager.default.removeItem(at: container.appending(path: file))
			}
			WidgetCenter.shared.reloadTimelines(ofKind: randomAlbumKind)
		} catch {
			logger.error("Couldn't write the accounts for the widget: \(error.localizedDescription, privacy: .public)")
		}
	}
	
	/// Writes an account's library albums for the random album widget, and has it pick again if they changed
	/// Only Tidal's albums, which the widget can open by their ID
	static func publish(albums: [MediaAlbum], service: any StreamingService, accountID: StreamingAccount.ID) {
		let albums = albums.filter { $0.id.provider == .tidal && Int($0.id.value) != nil }
		let ids = albums.compactMap { Int($0.id.value) }
		guard ids != publishedAlbumIds[accountID], let container else {
			return
		}
		let snapshots = albums.map { album in
			AlbumSnapshot(
				id: Int(album.id.value) ?? 0,
				title: album.title,
				artist: album.artists.map(\.name).joined(separator: ", "),
				coverUrl: album.artwork.flatMap { service.artworkURL(for: $0, size: 320) }
			)
		}
		// Small, and only written when the albums change
		do {
			let data = try JSONEncoder().encode(snapshots)
			// The system hands out the container's path before the folder exists
			try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
			try data.write(to: container.appending(path: albumsFileName(for: accountID)), options: .atomic)
			publishedAlbumIds[accountID] = ids
			WidgetCenter.shared.reloadTimelines(ofKind: randomAlbumKind)
		} catch {
			logger.error("Couldn't write the albums for the widget: \(error.localizedDescription, privacy: .public)")
		}
	}
	
	/// The album a widget's Play button asks for, taken so it plays once
	static func takePlayAlbumRequest() -> PlayAlbumRequest? {
		guard let container else { return nil }
		let file = container.appending(path: playAlbumFileName)
		defer { try? FileManager.default.removeItem(at: file) }
		guard let data = try? Data(contentsOf: file) else { return nil }
		// Widgets of older versions wrote just the album ID
		return (try? JSONDecoder().decode(PlayAlbumRequest.self, from: data))
			?? String(data: data, encoding: .utf8).flatMap(Int.init).map { PlayAlbumRequest(albumID: $0, accountID: nil) }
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
	/// like `tondal://album/123?play&account=<UUID>`, or the command, like `tondal://play`
	enum Link {
		case tidal(TidalLink)
		case playAlbum(id: Int, accountID: UUID?)
		case command(ControlCommand)
		
		init?(url: URL) {
			guard url.scheme?.lowercased() == "tondal" else { return nil }
			if let host = url.host(), let command = ControlCommand(rawValue: host.lowercased()) {
				self = .command(command)
				return
			}
			let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
			let plays = queryItems.contains { $0.name == "play" }
			if plays, url.host()?.lowercased() == "album", let id = url.pathComponents.last.flatMap(Int.init) {
				let accountID = queryItems.first { $0.name == "account" }?.value.flatMap(UUID.init(uuidString:))
				self = .playAlbum(id: id, accountID: accountID)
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
