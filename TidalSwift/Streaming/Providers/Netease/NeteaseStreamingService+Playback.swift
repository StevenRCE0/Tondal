import Foundation
@preconcurrency import NeteaseCloudMusicAPI

extension NeteaseStreamingService {
	/// NetEase delivers the best level the account may stream up to the one asked for. Its stream URLs are plain files and expire after a while.
	func playbackSource(for track: MediaID, quality: AudioQualityTier, preferSpatialAudio: Bool) async throws -> PlaybackSource {
		let trackID = try intValue(of: track, kind: .track)
		let level: SoundQualityType = preferSpatialAudio ? .sky : quality.neteaseLevel
		let answer = try await call(NeteaseSongURLAnswer.self) { try await client.songUrlV1(ids: [trackID], level: level) }
		guard let song = answer.data?.first(where: { $0.id == trackID }),
			  let url = NeteaseLinks.secure(song.url) else {
			throw StreamingServiceError.notFound(track)
		}
		var source = PlaybackSource(
			url: url,
			pathExtension: song.type.map { $0.lowercased() } ?? (url.pathExtension.isEmpty ? "mp3" : url.pathExtension),
			isSpatialAudio: song.level == "sky",
			deliveredQuality: AudioQualityTier(neteaseLevel: song.level),
			sampleRate: song.sr.map(Double.init)
		)
		source.isPreview = song.freeTrialInfo != nil
		return source
	}

	func artworkURL(for artwork: MediaArtwork, size: Int) -> URL? {
		artwork.neteaseImageURL(size: size)
	}
}
