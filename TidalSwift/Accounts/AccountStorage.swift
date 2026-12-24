import Foundation

/// Where an account keeps its files and settings.
///
/// The account carried over from before there were several (`isLegacy`) keeps the locations of that time, so nothing has to move:
/// state files in `State`, the offline database `offline.sqlite`, UserDefaults keys without prefix and downloads in ~/Music/Tidal.
/// Every other account gets its own folder in `Accounts`, keys prefixed with its ID and downloads in ~/Music/<user>'s <service> Library,
/// or ~/Music/Tondal/<ID> if it was added before download folders had names.
nonisolated struct AccountStorage: Hashable, Sendable {
	let accountID: StreamingAccount.ID
	let isLegacy: Bool
	var downloadFolderName: String? = nil

	static var appSupportFolder: URL {
		let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL.temporaryDirectory
		return appSupport.appending(path: "TidalSwift", directoryHint: .isDirectory)
	}

	private var accountFolder: URL {
		isLegacy ? Self.appSupportFolder : Self.appSupportFolder.appending(path: "Accounts/\(accountID.uuidString)", directoryHint: .isDirectory)
	}

	var stateFolder: URL {
		accountFolder.appending(path: "State", directoryHint: .isDirectory)
	}

	var offlineDatabaseURL: URL {
		accountFolder.appending(path: "offline.sqlite", directoryHint: .notDirectory)
	}

	var defaultDownloadFolder: DownloadFolder {
		if isLegacy {
			return .defaultFolder
		}
		let path = downloadFolderName ?? "Tondal/\(accountID.uuidString)"
		return DownloadFolder(url: DownloadFolder.musicDirectory.appending(path: path, directoryHint: .isDirectory))
	}

	func defaultsKey(_ key: String) -> String {
		isLegacy ? key : "\(accountID.uuidString).\(key)"
	}

	/// The UserDefaults keys an account writes, removed with it
	static let defaultsKeys = ["SortingState", "NewReleasesIncludeEps", "ViewStateHistoryMaxItems", "DownloadFolderBookmark", "MediaFolderBookmark", "audioQuality", "preferDolbyAtmos"]

	/// Removes the account's settings and files apart from downloads, which ``Offline/removeAll()`` deletes
	func removeAll() {
		for key in Self.defaultsKeys {
			UserDefaults.standard.removeObject(forKey: defaultsKey(key))
		}
		if isLegacy {
			try? FileManager.default.removeItem(at: stateFolder)
			for suffix in ["", "-wal", "-shm"] {
				try? FileManager.default.removeItem(at: URL(filePath: offlineDatabaseURL.path + suffix))
			}
		} else {
			try? FileManager.default.removeItem(at: accountFolder)
		}
	}
}
