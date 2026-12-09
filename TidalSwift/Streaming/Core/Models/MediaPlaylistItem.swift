import Foundation

/// An entry of a playlist. The same track can be in a playlist more than once, so entries are edited by their index.
nonisolated enum MediaPlaylistItem: Hashable, Codable, Sendable {
	case track(MediaTrack)
	case video(MediaVideo)
	
	var mediaID: MediaID {
		switch self {
		case let .track(track): track.id
		case let .video(video): video.id
		}
	}
	
	var title: String {
		switch self {
		case let .track(track): track.title
		case let .video(video): video.title
		}
	}
	
	var artists: [MediaArtist] {
		switch self {
		case let .track(track): track.artists
		case let .video(video): video.artists
		}
	}
	
	var duration: TimeInterval {
		switch self {
		case let .track(track): track.duration
		case let .video(video): video.duration
		}
	}
	
	var track: MediaTrack? {
		guard case let .track(track) = self else { return nil }
		return track
	}
	
	var video: MediaVideo? {
		guard case let .video(video) = self else { return nil }
		return video
	}
}
