//
//  ArtworkCache.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 08.12.26.
//

import CryptoKit
import Foundation
import ImageIO
import OSLog
import SwiftUI

nonisolated private let logger = Logger(category: "ArtworkCache")

#if canImport(AppKit)
typealias ArtworkPlatformImage = NSImage
#else
typealias ArtworkPlatformImage = UIImage
#endif

private struct ArtworkRequestKey: Hashable, Sendable {
	let url: URL
	let maxPixelSize: Int?
}

private actor InflightArtworkTasks {
	private var tasks: [ArtworkRequestKey: Task<ArtworkPlatformImage?, Never>] = [:]
	
	func run(for key: ArtworkRequestKey, operation: @escaping @Sendable () async -> ArtworkPlatformImage?) async -> ArtworkPlatformImage? {
		if let existing = tasks[key] {
			return await existing.value
		}
		let task = Task {
			await operation()
		}
		tasks[key] = task
		defer { tasks[key] = nil }
		return await task.value
	}
}

private actor DiskCacheMaintenance {
	private var writesSinceLastTrim = 0
	private var isTrimming = false
	
	func recordWrite(trimHandler: @escaping @Sendable () -> Void) {
		writesSinceLastTrim += 1
		guard writesSinceLastTrim >= 25, !isTrimming else { return }
		writesSinceLastTrim = 0
		isTrimming = true
		Task.detached(priority: .utility) {
			trimHandler()
			await self.finishTrim()
		}
	}
	
	func trimNow(trimHandler: @escaping @Sendable () -> Void) {
		guard !isTrimming else { return }
		writesSinceLastTrim = 0
		isTrimming = true
		Task.detached(priority: .utility) {
			trimHandler()
			await self.finishTrim()
		}
	}
	
	private func finishTrim() {
		isTrimming = false
	}
}

/// Two-tier (in-memory `NSCache` + disk `Caches/TidalSwift/Artworks`) artwork and thumbnail cache.
/// All disk I/O, network fetches, and ImageIO downsampling/decoding run off `@MainActor`.
nonisolated final class ArtworkCache: @unchecked Sendable {
	static let shared = ArtworkCache()
	
	private static let memoryCountLimit = 800
	private static let memoryTotalCostLimit = 128 * 1024 * 1024 // 128 MB
	private static let maxDiskCacheBytes: Int64 = 500 * 1024 * 1024 // 500 MB
	private static let targetDiskCacheBytes: Int64 = 400 * 1024 * 1024 // 400 MB
	private static let lruTouchInterval: TimeInterval = 60 * 60 // 1 hour
	
	private let memoryCache = NSCache<NSString, ArtworkPlatformImage>()
	private let inflight = InflightArtworkTasks()
	private let maintenance = DiskCacheMaintenance()
	private let cacheDirectory: URL?
	
	private init() {
		memoryCache.countLimit = Self.memoryCountLimit
		memoryCache.totalCostLimit = Self.memoryTotalCostLimit
		if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
			let dir = caches.appendingPathComponent("TidalSwift/Artworks", isDirectory: true)
			try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
			cacheDirectory = dir
		} else {
			cacheDirectory = nil
		}
	}
	
	func cachedPlatformImage(for url: URL, maxPixelSize: Int? = nil) -> ArtworkPlatformImage? {
		memoryCache.object(forKey: memoryCacheKey(for: url, maxPixelSize: maxPixelSize))
	}
	
	@concurrent
	func platformImage(from url: URL, maxPixelSize: Int? = nil) async -> ArtworkPlatformImage? {
		let cacheKey = memoryCacheKey(for: url, maxPixelSize: maxPixelSize)
		if let cached = memoryCache.object(forKey: cacheKey) {
			return cached
		}
		let requestKey = ArtworkRequestKey(url: url, maxPixelSize: maxPixelSize)
		return await inflight.run(for: requestKey) { [self] in
			let cacheKey = memoryCacheKey(for: url, maxPixelSize: maxPixelSize)
			if let diskData = readFromDisk(for: url),
			   let decoded = decodeImage(from: diskData, maxPixelSize: maxPixelSize) {
				memoryCache.setObject(decoded.image, forKey: cacheKey, cost: decoded.cost)
				return decoded.image
			}
			guard let data = await fetchData(from: url),
				  let decoded = decodeImage(from: data, maxPixelSize: maxPixelSize) else {
				return nil
			}
			writeToDisk(data, for: url)
			memoryCache.setObject(decoded.image, forKey: cacheKey, cost: decoded.cost)
			return decoded.image
		}
	}
	
	/// Pre-caches artwork bytes to disk for offline use with bounded concurrency.
	@concurrent
	func prefetch(urls: [URL], maxConcurrent: Int = 4) async {
		let uniqueURLs = Array(Set(urls))
		guard !uniqueURLs.isEmpty else { return }
		
		let missing = uniqueURLs.filter { url in
			if let fileURL = diskURL(for: url), FileManager.default.fileExists(atPath: fileURL.path) {
				return false
			}
			return true
		}
		guard !missing.isEmpty else { return }
		
		await withTaskGroup(of: Void.self) { group in
			var iterator = missing.makeIterator()
			for _ in 0..<min(maxConcurrent, missing.count) {
				if let url = iterator.next() {
					group.addTask { [self] in
						await cacheToDiskIfNeeded(url)
					}
				}
			}
			while await group.next() != nil {
				if Task.isCancelled { break }
				if let url = iterator.next() {
					group.addTask { [self] in
						await cacheToDiskIfNeeded(url)
					}
				}
			}
		}
		await maintenance.trimNow { [self] in
			trimDiskCacheIfNeeded()
		}
	}
	
	/// Clears both the in-memory thumbnail cache and all cached artwork files on disk.
	func clearCache() {
		memoryCache.removeAllObjects()
		guard let cacheDirectory else { return }
		do {
			if FileManager.default.fileExists(atPath: cacheDirectory.path) {
				try FileManager.default.removeItem(at: cacheDirectory)
			}
			try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
		} catch {
			logger.debug("Failed to clear artwork disk cache: \(error.localizedDescription)")
		}
	}
	
	private func memoryCacheKey(for url: URL, maxPixelSize: Int?) -> NSString {
		"\(url.absoluteString)#\(maxPixelSize ?? 0)" as NSString
	}
	
	private func cacheToDiskIfNeeded(_ url: URL) async {
		if let fileURL = diskURL(for: url), FileManager.default.fileExists(atPath: fileURL.path) {
			return
		}
		guard let data = await fetchData(from: url) else { return }
		writeToDisk(data, for: url, scheduleTrim: false)
	}
	
	private func fetchData(from url: URL) async -> Data? {
		do {
			let (data, response) = try await URLSession.shared.data(from: url)
			if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
				return nil
			}
			return data
		} catch {
			return nil
		}
	}
	
	private func diskURL(for url: URL) -> URL? {
		guard let cacheDirectory else { return nil }
		let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
		let hex = digest.map { String(format: "%02x", $0) }.joined()
		return cacheDirectory.appendingPathComponent(hex)
	}
	
	private func readFromDisk(for url: URL) -> Data? {
		guard let fileURL = diskURL(for: url),
			  FileManager.default.fileExists(atPath: fileURL.path),
			  let data = try? Data(contentsOf: fileURL) else {
			return nil
		}
		touchDiskFileIfNeeded(fileURL)
		return data
	}
	
	private func touchDiskFileIfNeeded(_ fileURL: URL) {
		guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]),
			  let modified = values.contentModificationDate else {
			return
		}
		if Date().timeIntervalSince(modified) >= Self.lruTouchInterval {
			try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fileURL.path)
		}
	}
	
	private func writeToDisk(_ data: Data, for url: URL, scheduleTrim: Bool = true) {
		guard let fileURL = diskURL(for: url) else { return }
		do {
			try data.write(to: fileURL, options: .atomic)
			if scheduleTrim {
				Task {
					await maintenance.recordWrite { [self] in
						trimDiskCacheIfNeeded()
					}
				}
			}
		} catch {
			logger.debug("Failed to write artwork cache file: \(error.localizedDescription)")
		}
	}
	
	private func trimDiskCacheIfNeeded() {
		guard let cacheDirectory else { return }
		let resourceKeys: Set<URLResourceKey> = [
			.isRegularFileKey,
			.contentModificationDateKey,
			.totalFileAllocatedSizeKey,
			.fileSizeKey
		]
		guard let fileURLs = try? FileManager.default.contentsOfDirectory(
			at: cacheDirectory,
			includingPropertiesForKeys: Array(resourceKeys),
			options: [.skipsHiddenFiles]
		) else {
			return
		}
		
		struct CachedFile {
			let url: URL
			let size: Int64
			let modified: Date
		}
		
		var files: [CachedFile] = []
		files.reserveCapacity(fileURLs.count)
		var totalBytes: Int64 = 0
		
		for fileURL in fileURLs {
			guard let values = try? fileURL.resourceValues(forKeys: resourceKeys),
				  values.isRegularFile == true else {
				continue
			}
			let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
			let modified = values.contentModificationDate ?? .distantPast
			totalBytes += size
			files.append(CachedFile(url: fileURL, size: size, modified: modified))
		}
		
		guard totalBytes > Self.maxDiskCacheBytes else { return }
		
		files.sort { $0.modified < $1.modified }
		var removedCount = 0
		for file in files {
			guard totalBytes > Self.targetDiskCacheBytes else { break }
			do {
				try FileManager.default.removeItem(at: file.url)
				totalBytes -= file.size
				removedCount += 1
			} catch {
				logger.debug("Failed to evict artwork cache file: \(error.localizedDescription)")
			}
		}
		if removedCount > 0 {
			logger.debug("Evicted \(removedCount) artwork cache files; remaining size \(totalBytes) bytes")
		}
	}
	
	private func decodeImage(from data: Data, maxPixelSize: Int?) -> (image: ArtworkPlatformImage, cost: Int)? {
		let sourceOptions: [CFString: Any] = [
			kCGImageSourceShouldCache: false
		]
		guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
			return nil
		}
		
		let cgImage: CGImage?
		if let maxPixelSize, maxPixelSize > 0 {
			let thumbnailOptions: [CFString: Any] = [
				kCGImageSourceCreateThumbnailFromImageAlways: true,
				kCGImageSourceCreateThumbnailWithTransform: true,
				kCGImageSourceShouldCacheImmediately: true,
				kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
			]
			cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
		} else {
			let decodeOptions: [CFString: Any] = [
				kCGImageSourceShouldCacheImmediately: true
			]
			cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions as CFDictionary)
		}
		
		guard let cgImage else { return nil }
		let cost = max(cgImage.bytesPerRow * cgImage.height, cgImage.width * cgImage.height * 4)
		#if canImport(AppKit)
		let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
		#else
		let image = UIImage(cgImage: cgImage)
		#endif
		return (image, cost)
	}
}
