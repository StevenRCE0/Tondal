import Foundation

/// Keeps the app's larger saved state in files.
///
/// UserDefaults rejects a domain holding 4 MB or more, and the view cache and the view history alone are several megabytes each.
nonisolated enum StateStore {
	enum Key: String, CaseIterable {
		case playbackInfo = "PlaybackInfo"
		case viewStateStack = "ViewStateStack"
		case viewStateHistory = "ViewStateHistory"
		case viewCache = "ViewCache"
	}

	/// `storage` nil is the app's own state, the player's: only `.playbackInfo`, which lives in the top `State` folder.
	/// `window` names one of the account's windows, whose columns and history are its own.
	private static func url(for key: Key, in storage: AccountStorage?, window: UUID? = nil) -> URL? {
		let folder = storage?.stateFolder ?? AccountStorage.appSupportFolder.appending(path: "State", directoryHint: .isDirectory)
		do {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		} catch {
			return nil
		}
		let name = window.map { "\(key.rawValue)-\($0.uuidString)" } ?? key.rawValue
		return folder.appendingPathComponent(name + ".json")
	}
	
	/// Falls back to the value an earlier version left in UserDefaults, and moves it into a file.
	/// Only state of the app or of the account carried over from that version can be there.
	static func data(for key: Key, in storage: AccountStorage?) -> Data? {
		if let url = url(for: key, in: storage), let data = try? Data(contentsOf: url) {
			removeLegacyValue(for: key)
			return data
		}
		guard storage?.isLegacy ?? true, let legacy = UserDefaults.standard.data(forKey: key.rawValue) else { return nil }
		set(legacy, for: key, in: storage)
		return legacy
	}
	
	/// The state of one of an account's windows
	static func data(for key: Key, in storage: AccountStorage, window: UUID) -> Data? {
		url(for: key, in: storage, window: window).flatMap { try? Data(contentsOf: $0) }
	}
	
	static func set(_ data: Data?, for key: Key, in storage: AccountStorage, window: UUID) {
		guard let url = url(for: key, in: storage, window: window) else { return }
		if let data {
			try? data.write(to: url, options: .atomic)
		} else {
			try? FileManager.default.removeItem(at: url)
		}
	}
	
	static func set(_ data: Data?, for key: Key, in storage: AccountStorage?) {
		guard let url = url(for: key, in: storage) else { return }
		if let data {
			do {
				try data.write(to: url, options: .atomic)
			} catch {
				// Keep whatever UserDefaults still holds if the file couldn't be written
				return
			}
		} else {
			try? FileManager.default.removeItem(at: url)
		}
		if storage?.isLegacy ?? true {
			removeLegacyValue(for: key)
		}
	}
	
	private static func removeLegacyValue(for key: Key) {
		if UserDefaults.standard.object(forKey: key.rawValue) != nil {
			UserDefaults.standard.removeObject(forKey: key.rawValue)
		}
	}
}
