//
//  DownloadFolder.swift
//  TidalSwift
//
//  Created by Claude on 08.12.26.
//

import Foundation
import OSLog
import TidalSwiftLib

nonisolated private let logger = Logger(category: "DownloadFolder")

/// The folder all downloads go to, ~/Music/Tidal unless the user picks another one.
///
/// Its contract, which cleaning relies on:
/// - `.tondal-library` marks the folder as a download library. A folder is only used if it has the marker or is empty.
/// - `Tracks/<track ID>.<variant>.<extension>`, the variant being `atmos` or the lowercased audio quality,
///   e.g. `Tracks/12345.hi_res_lossless.flac` or `Tracks/12345.atmos.mp4`
/// - `Videos/<video ID>.mp4`
/// - `<name>.partial` while a file downloads, renamed when it's complete
///
/// The app owns `Tracks` and `Videos`, so cleaning removes everything in them that isn't a complete download.
/// It never touches anything else in the folder.
nonisolated struct DownloadFolder: Sendable, Equatable {
	let url: URL
	
	static let markerName = ".tondal-library"
	static let partialExtension = "partial"
	
	init(url: URL) {
		self.url = url.standardizedFileURL
	}
	
	var tracksURL: URL { url.appending(path: "Tracks", directoryHint: .isDirectory) }
	var videosURL: URL { url.appending(path: "Videos", directoryHint: .isDirectory) }
	private var markerURL: URL { url.appending(path: Self.markerName, directoryHint: .notDirectory) }
	
	/// ~/Music/Tidal. Inside the sandbox ~/Music is reached through the container, which the music entitlement allows.
	static var defaultFolder: DownloadFolder {
		DownloadFolder(url: musicDirectory.appending(path: "Tidal", directoryHint: .isDirectory))
	}
	
	/// Where older versions kept downloads: tracks at the top level, videos in `Videos`
	static var legacyURL: URL {
		musicDirectory.appending(path: "TidalSwift Offline Library", directoryHint: .isDirectory)
	}
	
	private static var musicDirectory: URL {
		let url = (try? FileManager.default.url(for: .musicDirectory, in: .userDomainMask, appropriateFor: nil, create: false))
			?? URL.documentsDirectory
		return url.resolvingSymlinksInPath()
	}
	
	// MARK: - Contract
	
	enum Problem: LocalizedError {
		case notEmpty
		case notWritable(Error)
		
		var errorDescription: String? {
			switch self {
			case .notEmpty:
				"The folder isn't empty"
			case .notWritable:
				"The folder can't be written to"
			}
		}
		
		var recoverySuggestion: String? {
			switch self {
			case .notEmpty:
				"Choose an empty folder or one that already holds Tondal downloads, so nothing else gets mixed in or cleaned away."
			case let .notWritable(error):
				error.localizedDescription
			}
		}
	}
	
	/// Whether the folder holds downloads already
	var isLibrary: Bool {
		FileManager.default.fileExists(atPath: markerURL.path(percentEncoded: false))
	}
	
	/// A library, or empty apart from hidden files like `.DS_Store`
	func checkUsable() throws(Problem) {
		guard !isLibrary else { return }
		let contents = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
		guard contents.isEmpty else {
			throw .notEmpty
		}
	}
	
	/// Creates the folder, its subfolders and its marker
	func prepare() throws(Problem) {
		do {
			for folder in [url, tracksURL, videosURL] {
				try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
			}
			if !isLibrary {
				try Data("Downloads of Tondal. Tracks and Videos are managed by the app.\n".utf8).write(to: markerURL)
			}
		} catch {
			throw .notWritable(error)
		}
	}
	
	func trackURL(fileName: String) -> URL {
		tracksURL.appending(path: fileName, directoryHint: .notDirectory)
	}
	
	func videoURL(fileName: String) -> URL {
		videosURL.appending(path: fileName, directoryHint: .notDirectory)
	}
	
	static func trackFileName(trackId: Int, variant: FileVariantMarker, pathExtension: String) -> String {
		"\(trackId).\(variant.rawValue).\(pathExtension)"
	}
	
	static func videoFileName(videoId: Int) -> String {
		"\(videoId).mp4"
	}
	
	/// Where a file goes while it downloads
	static func partialURL(for url: URL) -> URL {
		url.appendingPathExtension(partialExtension)
	}
	
	/// The track ID and variant of a file named by the contract
	static func parseTrackFileName(_ fileName: String) -> (trackId: Int, variant: FileVariantMarker)? {
		let parts = fileName.split(separator: ".", omittingEmptySubsequences: false)
		guard parts.count == 3,
			  let trackId = Int(parts[0]),
			  let variant = FileVariantMarker(rawValue: String(parts[1])),
			  !parts[2].isEmpty,
			  parts[2] != partialExtension else {
			return nil
		}
		return (trackId, variant)
	}
	
	static func parseVideoFileName(_ fileName: String) -> Int? {
		let parts = fileName.split(separator: ".", omittingEmptySubsequences: false)
		guard parts.count == 2, parts[1] == "mp4" else { return nil }
		return Int(parts[0])
	}
	
	// MARK: - Moving
	
	/// Moves the downloads of `source` in here, keeping files that exist here already
	func takeOver(from source: DownloadFolder) {
		guard source != self else { return }
		moveContents(of: source.tracksURL, to: tracksURL)
		moveContents(of: source.videosURL, to: videosURL)
		source.removeIfEmpty()
	}
	
	/// Moves the downloads of older versions in here: tracks from the top level, videos from `Videos`
	func takeOverLegacyFolder() {
		let legacyURL = Self.legacyURL.standardizedFileURL
		guard legacyURL != url,
			  FileManager.default.fileExists(atPath: legacyURL.path(percentEncoded: false)) else {
			return
		}
		logger.info("Moving downloads from \(legacyURL.path(percentEncoded: false), privacy: .public) to \(url.path(percentEncoded: false), privacy: .public)")
		moveContents(of: legacyURL, to: tracksURL, where: { $0.lastPathComponent != "Videos" }, renamed: Self.contractName(ofLegacyTrack:))
		moveContents(of: legacyURL.appending(path: "Videos", directoryHint: .isDirectory), to: videosURL)
		removeFolderIfEmpty(legacyURL.appending(path: "Videos", directoryHint: .isDirectory))
		removeFolderIfEmpty(legacyURL)
	}
	
	/// Removes `Tracks`, `Videos` and the marker if nothing else is left, then the folder if it's empty too
	private func removeIfEmpty() {
		removeFolderIfEmpty(tracksURL)
		removeFolderIfEmpty(videosURL)
		let contents = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
		if contents.isEmpty {
			try? FileManager.default.removeItem(at: markerURL)
			removeFolderIfEmpty(url)
		}
	}
	
	/// The first versions named tracks `<track ID>.flac`, which were lossless
	private static func contractName(ofLegacyTrack fileName: String) -> String {
		let parts = fileName.split(separator: ".", omittingEmptySubsequences: false)
		guard parts.count == 2, let trackId = Int(parts[0]), parts[1] == "flac" else {
			return fileName
		}
		return trackFileName(trackId: trackId, variant: .stereo(.high), pathExtension: "flac")
	}
	
	private func moveContents(
		of source: URL,
		to destination: URL,
		where include: (URL) -> Bool = { _ in true },
		renamed rename: (String) -> String = { $0 }
	) {
		guard let contents = try? FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
			return
		}
		try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
		for item in contents where include(item) {
			let target = destination.appending(path: rename(item.lastPathComponent), directoryHint: .notDirectory)
			if FileManager.default.fileExists(atPath: target.path(percentEncoded: false)) {
				try? FileManager.default.removeItem(at: item)
				continue
			}
			do {
				try FileManager.default.moveItem(at: item, to: target)
			} catch {
				logger.error("Couldn't move \(item.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
			}
		}
	}
	
	/// Ignores hidden files like `.DS_Store`, which go with the folder
	private func removeFolderIfEmpty(_ folder: URL) {
		let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [folder]
		if contents.isEmpty {
			try? FileManager.default.removeItem(at: folder)
		}
	}
}

/// The variant part of a track's file name
nonisolated enum FileVariantMarker: Sendable, Equatable {
	case dolbyAtmos
	case stereo(AudioQuality)
	
	init?(rawValue: String) {
		if rawValue == "atmos" {
			self = .dolbyAtmos
		} else if let quality = AudioQuality(rawValue: rawValue.uppercased()) {
			self = .stereo(quality)
		} else {
			return nil
		}
	}
	
	var rawValue: String {
		switch self {
		case .dolbyAtmos:
			"atmos"
		case let .stereo(quality):
			quality.rawValue.lowercased()
		}
	}
}
