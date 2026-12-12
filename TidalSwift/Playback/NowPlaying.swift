//
//  NowPlaying.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 23.10.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import MediaPlayer

/// Publishes the current track to the system's Now Playing info and receives its remote commands,
/// which is how the media keys, Control Center and headphone buttons reach the app
final class NowPlaying {
	private var artworkTrackID: MediaID?
	
	struct Commands {
		let play: @MainActor () -> Void
		let pause: @MainActor () -> Void
		let togglePlay: @MainActor () -> Void
		let next: @MainActor () -> Void
		let previous: @MainActor () -> Void
		let seek: @MainActor (Double) -> Void
	}
	
	func register(_ commands: Commands) {
		let center = MPRemoteCommandCenter.shared()
		// The handlers aren't guaranteed to be called on the main thread
		func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
			command.addTarget { @Sendable _ in
				Task { @MainActor in action() }
				return .success
			}
		}
		add(center.playCommand, commands.play)
		add(center.pauseCommand, commands.pause)
		add(center.togglePlayPauseCommand, commands.togglePlay)
		add(center.nextTrackCommand, commands.next)
		add(center.previousTrackCommand, commands.previous)
		center.changePlaybackPositionCommand.addTarget { @Sendable event in
			guard let event = event as? MPChangePlaybackPositionCommandEvent else {
				return .commandFailed
			}
			let position = event.positionTime
			Task { @MainActor in commands.seek(position) }
			return .success
		}
	}
	
	/// - Parameter artworkURL: The cover, which the player resolves through the service that owns the track
	func update(track: MediaTrack, artworkURL: URL?) {
		let trackID = track.id
		var info: [String: Any] = [
			MPMediaItemPropertyTitle: track.title,
			MPMediaItemPropertyArtist: track.artists.map(\.name).joined(separator: ", "),
			MPMediaItemPropertyAlbumTitle: track.album?.title ?? "",
			MPMediaItemPropertyPlaybackDuration: track.duration,
			MPNowPlayingInfoPropertyElapsedPlaybackTime: 0.0,
			MPNowPlayingInfoPropertyPlaybackRate: 0.0,
		]
		// Keep the artwork while the same track is set again, e.g. after a failed load
		if artworkTrackID == trackID, let artwork = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] {
			info[MPMediaItemPropertyArtwork] = artwork
		}
		
		guard artworkTrackID != trackID, let url = artworkURL else {
			MPNowPlayingInfoCenter.default().nowPlayingInfo = info
			return
		}
		artworkTrackID = trackID
		if let cached = ArtworkCache.shared.cachedPlatformImage(for: url, maxPixelSize: 640) {
			info[MPMediaItemPropertyArtwork] = Self.artwork(from: cached)
			MPNowPlayingInfoCenter.default().nowPlayingInfo = info
			return
		}
		MPNowPlayingInfoCenter.default().nowPlayingInfo = info
		Task {
			guard let image = await ArtworkCache.shared.platformImage(from: url, maxPixelSize: 640),
				  artworkTrackID == trackID,
				  var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else {
				return
			}
			info[MPMediaItemPropertyArtwork] = Self.artwork(from: image)
			MPNowPlayingInfoCenter.default().nowPlayingInfo = info
		}
	}
	
	// The request handler is called off the main thread, so the artwork is built outside the main actor
	nonisolated private static func artwork(from image: ArtworkPlatformImage) -> MPMediaItemArtwork {
		let image = image
		return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
	}
	
	func update(playing: Bool, elapsed: Double) {
		let center = MPNowPlayingInfoCenter.default()
		if var info = center.nowPlayingInfo {
			info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
			info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
			center.nowPlayingInfo = info
		}
		center.playbackState = playing ? .playing : .paused
	}
	
	func clear() {
		artworkTrackID = nil
		MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
		MPNowPlayingInfoCenter.default().playbackState = .stopped
	}
}
