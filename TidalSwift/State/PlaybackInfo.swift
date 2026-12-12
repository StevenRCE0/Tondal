//
//  PlaybackInfo.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

@Observable
final class PlaybackInfo {
	var fraction: CGFloat = 0.0
	var playbackTimeInfo: String = "0:00 / 0:00"
	var activeLyricsLine: Int? // Only kept up to date while lyrics following is enabled
	var playing: Bool = false {
		didSet {
			if playing != oldValue {
				onPlayingChange?(playing)
			}
		}
	}
	var loading = false // Fetching the stream or buffering
	var seekable = false // Only once the current track's duration is known
	var volume: Float = 1.0 {
		didSet {
			hasUnsavedChanges = true
			if !isAdoptingDeviceVolume {
				onVolumeChange?(volume)
			}
		}
	}
	var shuffle: Bool = false {
		didSet {
			hasUnsavedChanges = true
			onShuffleChange?(shuffle)
		}
	}
	var repeatState: RepeatState = .off { didSet { hasUnsavedChanges = true } }
	var pauseAfter: Bool = false { didSet { hasUnsavedChanges = true } }
	
	/// Silences the output without touching ``volume``, so unmuting plays at the volume there is, never louder.
	/// Setting the volume to 0 mutes, and raising it above 0 unmutes, but neither changes the other.
	var isMuted = false {
		didSet {
			if isMuted != oldValue {
				hasUnsavedChanges = true
				onMuteChange?(isMuted)
			}
		}
	}
	@ObservationIgnored var onMuteChange: ((Bool) -> Void)?

	@ObservationIgnored var hasUnsavedChanges = false
	
	@ObservationIgnored var onVolumeChange: ((Float) -> Void)?
	@ObservationIgnored var onPlayingChange: ((Bool) -> Void)?
	@ObservationIgnored private var isAdoptingDeviceVolume = false
	
	/// Puts back the saved volume and mute, without applying either, which the player does once it knows where the volume goes
	func restore(volume: Float, isMuted: Bool) {
		isAdoptingDeviceVolume = true
		self.volume = volume
		isAdoptingDeviceVolume = false
		let onMuteChange = onMuteChange
		self.onMuteChange = nil
		self.isMuted = isMuted
		self.onMuteChange = onMuteChange
	}
	
	/// Shows a volume the output device changed to by itself, like with the keyboard's volume keys, without setting it again
	func adoptDeviceVolume(_ deviceVolume: Float) {
		isAdoptingDeviceVolume = true
		volume = deviceVolume
		isAdoptingDeviceVolume = false
	}
	@ObservationIgnored var onShuffleChange: ((Bool) -> Void)?
}

nonisolated enum RepeatState: Int, CaseIterable, Codable {
	case off
	case all
	case single
}

extension CaseIterable where Self: Equatable {
	func next() -> Self {
		let all = Self.allCases
		let idx = all.firstIndex(of: self)!
		let next = all.index(after: idx)
		return all[next == all.endIndex ? all.startIndex : next]
	}
}

nonisolated struct CodablePlaybackInfo: Codable {
	// PlaybackInfo
	var fraction: CGFloat
	var volume: Float
	/// Missing in state saved before muting was kept apart from the volume
	var isMuted: Bool?
	var shuffle: Bool
	var repeatState: RepeatState
	var pauseAfter: Bool
	
	// QueueInfo
	var nonShuffledQueue: [SavedTrack]
	var queue: [SavedTrack]
	var currentIndex: Int
	
	var history: [SavedTrack]
	var maxHistoryItems: Int
	
	/// The account the queue belongs to. Missing in state saved before there were accounts, which belongs to the account carried over then.
	var accountID: StreamingAccount.ID?
}

/// A track of the saved queue. Queues saved before there were other providers hold Tidal's own tracks, which load as theirs.
struct SavedTrack: Codable {
	let track: MediaTrack
	
	init(_ track: MediaTrack) {
		self.track = track
	}
	
	private enum CodingKeys: String, CodingKey {
		case media
	}
	
	init(from decoder: any Decoder) throws {
		if let container = try? decoder.container(keyedBy: CodingKeys.self),
		   let track = try container.decodeIfPresent(MediaTrack.self, forKey: .media) {
			self.track = track
		} else {
			track = try Track(from: decoder).media
		}
	}
	
	func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(track, forKey: .media)
	}
}
