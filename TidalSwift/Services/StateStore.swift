//
//  StateStore.swift
//  TidalSwift
//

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

	private static let folder: URL? = {
		guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
			return nil
		}
		let folder = appSupport
			.appendingPathComponent("TidalSwift", isDirectory: true)
			.appendingPathComponent("State", isDirectory: true)
		try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		return folder
	}()

	private static func url(for key: Key) -> URL? {
		folder?.appendingPathComponent(key.rawValue + ".json")
	}

	/// Falls back to the value an earlier version left in UserDefaults, and moves it into a file.
	static func data(for key: Key) -> Data? {
		if let url = url(for: key), let data = try? Data(contentsOf: url) {
			removeLegacyValue(for: key)
			return data
		}
		guard let legacy = UserDefaults.standard.data(forKey: key.rawValue) else { return nil }
		set(legacy, for: key)
		return legacy
	}

	static func set(_ data: Data?, for key: Key) {
		guard let url = url(for: key) else { return }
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
		removeLegacyValue(for: key)
	}

	static func removeAll() {
		for key in Key.allCases {
			set(nil, for: key)
		}
	}

	private static func removeLegacyValue(for key: Key) {
		if UserDefaults.standard.object(forKey: key.rawValue) != nil {
			UserDefaults.standard.removeObject(forKey: key.rawValue)
		}
	}
}
