import Foundation

protocol StreamingPlayback: AnyObject {
	/// Resolves a playable stream. The provider may deliver a lower quality than asked for, see ``PlaybackSource/deliveredQuality``.
	func playbackSource(for track: MediaID, quality: AudioQualityTier, preferSpatialAudio: Bool) async throws -> PlaybackSource
	/// A stream URL AVPlayer plays directly, ``StreamingCapabilities/videos``
	func videoURL(for video: MediaID) async throws -> URL
}

extension StreamingPlayback {
	func videoURL(for video: MediaID) async throws -> URL {
		throw StreamingServiceError.unsupported(.videos)
	}
}
