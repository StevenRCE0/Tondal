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
	private static let legacyAlbumsFileName = "LibraryAlbums.json"
	private static let accountsFileName = "Accounts.json"
	private static let playAlbumFileName = "PlayAlbumRequest"
	private static let appBundleIdentifier = "org.rcex.TidalSwift"
	
	struct AlbumSnapshot: Codable, Equatable {
		let id: Int
		let title: String
		let artist: String
		let coverUrl: URL?
	}
	
	struct AccountSnapshot: Codable, Equatable {
		let id: UUID
		let name: String
	}
	
	struct PlayAlbumRequest: Codable {
		let albumID: Int
		let accountID: UUID?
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
	
	private static var container: URL? {
		appGroup.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
	}
	
	static var accounts: [AccountSnapshot] {
		guard let container, let data = try? Data(contentsOf: container.appending(path: accountsFileName)) else {
			return []
		}
		return (try? JSONDecoder().decode([AccountSnapshot].self, from: data)) ?? []
	}
	
	static func resolvedAccountID(_ accountID: UUID?) -> UUID? {
		let accounts = accounts
		if let accountID, accounts.contains(where: { $0.id == accountID }) {
			return accountID
		}
		return accounts.first?.id
	}
	
	static func albums(for accountID: UUID?) -> [AlbumSnapshot] {
		let fileName = accountID.map { "LibraryAlbums-\($0.uuidString).json" } ?? legacyAlbumsFileName
		guard let container, let data = try? Data(contentsOf: container.appending(path: fileName)) else {
			return []
		}
		return (try? JSONDecoder().decode([AlbumSnapshot].self, from: data)) ?? []
	}
	
	static var isPlaying: Bool {
		defaults?.bool(forKey: isPlayingKey) ?? false
	}
	
	static func url(forAlbum id: Int, plays: Bool = false, accountID: UUID? = nil) -> URL? {
		var components = URLComponents()
		components.scheme = "tondal"
		components.host = "album"
		components.path = "/\(id)"
		var queryItems: [URLQueryItem] = []
		if plays {
			queryItems.append(URLQueryItem(name: "play", value: nil))
		}
		if let accountID {
			queryItems.append(URLQueryItem(name: "account", value: accountID.uuidString))
		}
		components.queryItems = queryItems.isEmpty ? nil : queryItems
		return components.url
	}
	
	static func play(albumId: Int, accountID: UUID?) {
		guard isAppRunning else {
			if let url = url(forAlbum: albumId, plays: true, accountID: accountID) {
				NSWorkspace.shared.open(url)
			}
			return
		}
		let request = PlayAlbumRequest(albumID: albumId, accountID: accountID)
		guard let container,
			  let data = try? JSONEncoder().encode(request),
			  (try? data.write(to: container.appending(path: playAlbumFileName), options: .atomic)) != nil else {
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
