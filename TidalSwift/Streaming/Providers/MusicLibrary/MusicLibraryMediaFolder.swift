#if os(macOS)
import Foundation
import Observation
import OSLog

nonisolated private let logger = Logger(category: "MusicLibraryMediaFolder")

/// The folder the user picked as the Music library's media folder, if any.
/// The sandbox only lets the app read ~/Music by itself, so picking the folder is what makes songs elsewhere playable. A bookmark keeps that access.
@Observable
final class MusicLibraryMediaFolder {
	enum Problem: LocalizedError {
		case noSongs
		case notAccessible(Error)

		var errorDescription: String? {
			switch self {
			case .noSongs:
				"The folder has no songs of the Music library"
			case .notAccessible:
				"The folder can't be accessed"
			}
		}

		var recoverySuggestion: String? {
			switch self {
			case .noSongs:
				"Choose the folder the Music app keeps its songs in. It's shown in the Music app's settings, under Files."
			case let .notAccessible(error):
				error.localizedDescription
			}
		}
	}

	private struct Selection: Codable {
		var url: URL
		var bookmark: Data
	}

	/// The picked folder, even while it can't be reached, e.g. because its drive isn't connected
	private(set) var url: URL?
	@ObservationIgnored private var accessedURL: URL?
	@ObservationIgnored private let defaultsKey: String

	init(storage: AccountStorage) {
		defaultsKey = storage.defaultsKey("MediaFolderBookmark")
		url = selection?.url
	}

	private var selection: Selection? {
		get {
			UserDefaults.standard.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(Selection.self, from: $0) }
		}
		set {
			UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: defaultsKey)
		}
	}

	/// The picked folder, ready to be read. Tried again each time until it works, as its drive may be connected later.
	func access() -> URL? {
		if let accessedURL {
			return accessedURL
		}
		guard let selection else { return nil }
		do {
			var isStale = false
			let resolved = try URL(
				resolvingBookmarkData: selection.bookmark,
				options: [.withSecurityScope, .withoutUI],
				relativeTo: nil,
				bookmarkDataIsStale: &isStale
			)
			guard resolved.startAccessingSecurityScopedResource() else {
				logger.error("Couldn't get access to the picked media folder")
				return nil
			}
			accessedURL = resolved
			if isStale || resolved != selection.url {
				let bookmark = isStale ? try? Self.bookmark(for: resolved) : nil
				self.selection = Selection(url: resolved, bookmark: bookmark ?? selection.bookmark)
				url = resolved
			}
			return resolved
		} catch {
			logger.error("The picked media folder can't be reached: \(error.localizedDescription, privacy: .public)")
			return nil
		}
	}

	/// `url` comes from an open panel, which grants access to it for now
	func select(_ url: URL) throws(Problem) {
		let bookmark: Data
		do {
			bookmark = try Self.bookmark(for: url)
		} catch {
			throw .notAccessible(error)
		}
		stopAccessing()
		selection = Selection(url: url, bookmark: bookmark)
		self.url = url
		_ = access()
	}

	func reset() {
		stopAccessing()
		selection = nil
		url = nil
	}

	private func stopAccessing() {
		accessedURL?.stopAccessingSecurityScopedResource()
		accessedURL = nil
	}

	/// The app only reads the library, so it asks for no more than that
	private static func bookmark(for url: URL) throws -> Data {
		try url.bookmarkData(
			options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
			includingResourceValuesForKeys: nil,
			relativeTo: nil
		)
	}

	/// Where `file` is if `folder` is the media folder: its own location if that's in `folder`,
	/// else the same place in `folder` as it has in `defaultFolder`, for a media folder that was moved or copied
	nonisolated static func location(of file: URL, in folder: URL, defaultFolder: URL?) -> URL? {
		if relativePath(of: file, in: folder) != nil {
			return file
		}
		return defaultFolder
			.flatMap { relativePath(of: file, in: $0) }
			.map { folder.appending(path: $0, directoryHint: .notDirectory) }
	}

	private nonisolated static func relativePath(of file: URL, in folder: URL) -> String? {
		let file = file.standardizedFileURL.pathComponents
		let folder = folder.standardizedFileURL.pathComponents
		guard file.count > folder.count, file.starts(with: folder) else { return nil }
		return file.dropFirst(folder.count).joined(separator: "/")
	}

	@concurrent
	nonisolated static func containsSongs(of snapshot: MusicLibrarySnapshot, in folder: URL) async -> Bool {
		snapshot.files.values.contains { file in
			location(of: file, in: folder, defaultFolder: snapshot.mediaFolder)
				.map { FileManager.default.isReadableFile(atPath: $0.path) } ?? false
		}
	}
}
#endif
