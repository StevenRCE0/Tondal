import AVFoundation
import Foundation

/// A resolved stream of one track. Short-lived: providers sign stream URLs, so resolve it right before playing or downloading.
struct PlaybackSource {
	/// Can be a custom-scheme URL that only ``makeAsset`` plays, e.g. for segmented streams
	let url: URL
	/// The file extension to store the stream with, e.g. "flac" or "m4a"
	let pathExtension: String
	let isSpatialAudio: Bool
	/// The quality the provider delivers, which can be lower than the requested one
	var deliveredQuality: AudioQualityTier?
	/// In Hz
	var sampleRate: Double?
	var bitDepth: Int?
	/// Only an excerpt of the track, see ``MediaAvailability/previewOnly``
	var isPreview = false
	/// An asset AVPlayer can play
	let makeAsset: (_ options: [String: Any]?) -> AVURLAsset
	/// Stores the whole stream in one file at the URL, replacing an existing one
	let download: (_ destination: URL) async throws -> Void
	
	/// A plain file or HTTP stream, which needs no special handling
	init(url: URL, pathExtension: String, isSpatialAudio: Bool = false, deliveredQuality: AudioQualityTier? = nil, sampleRate: Double? = nil, bitDepth: Int? = nil) {
		self.init(
			url: url,
			pathExtension: pathExtension,
			isSpatialAudio: isSpatialAudio,
			deliveredQuality: deliveredQuality,
			sampleRate: sampleRate,
			bitDepth: bitDepth,
			makeAsset: { AVURLAsset(url: url, options: $0) },
			download: { destination in
				let (temporaryURL, _) = try await URLSession.shared.download(from: url)
				if FileManager.default.fileExists(atPath: destination.path) {
					try FileManager.default.removeItem(at: destination)
				}
				try FileManager.default.moveItem(at: temporaryURL, to: destination)
			}
		)
	}
	
	init(url: URL, pathExtension: String, isSpatialAudio: Bool, deliveredQuality: AudioQualityTier?, sampleRate: Double?, bitDepth: Int?, makeAsset: @escaping (_ options: [String: Any]?) -> AVURLAsset, download: @escaping (_ destination: URL) async throws -> Void) {
		self.url = url
		self.pathExtension = pathExtension
		self.isSpatialAudio = isSpatialAudio
		self.deliveredQuality = deliveredQuality
		self.sampleRate = sampleRate
		self.bitDepth = bitDepth
		self.makeAsset = makeAsset
		self.download = download
	}
}
