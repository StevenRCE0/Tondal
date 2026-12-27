import Foundation
import TidalSwiftLib

extension TidalStreamingService {
	func playbackSource(for track: MediaID, quality: AudioQualityTier, preferSpatialAudio: Bool) async throws -> PlaybackSource {
		let trackId = try intValue(of: track, kind: .track)
		let tidalTrack: Track
		if let known = knownTrack(trackId) {
			tidalTrack = known
		} else {
			tidalTrack = try await session.track(trackId: trackId).orThrow(.notFound(track))
		}
		return try await playbackSource(for: tidalTrack, quality: quality, preferSpatialAudio: preferSpatialAudio)
	}
	
	/// Saves looking the track up again where a TidalSwiftLib track is at hand
	func playbackSource(for track: Track, quality: AudioQualityTier, preferSpatialAudio: Bool) async throws -> PlaybackSource {
		let stream = try await track.audioStream(session: session, audioQuality: AudioQuality(quality), preferDolbyAtmos: preferSpatialAudio).orThrow()
		return PlaybackSource(stream)
	}
	
	func videoURL(for video: MediaID) async throws -> URL {
		let tidalVideo = try await session.video(videoId: intValue(of: video, kind: .video)).orThrow(.notFound(video))
		return try await tidalVideo.videoUrl(session: session).orThrow()
	}
}

extension PlaybackSource {
	init(_ stream: AudioStream) {
		self.init(
			url: stream.url,
			pathExtension: stream.pathExtension,
			isSpatialAudio: stream.isDolbyAtmos,
			deliveredQuality: stream.audioQuality.map(AudioQualityTier.init),
			sampleRate: stream.sampleRate.map(Double.init),
			bitDepth: stream.bitDepth,
			makeAsset: { stream.makeAsset(options: $0) },
			download: { try await stream.download(to: $0) }
		)
	}
}
