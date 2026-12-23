//
//  Player.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 21.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import AVFoundation
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "Player")

/// What the player plays for: the account whose window last changed the queue
struct PlaybackContext {
	let accountID: StreamingAccount.ID
	/// Only for Tidal accounts
	let session: Session?
	let streaming: StreamingServiceRegistry
	/// Only for Tidal accounts
	let offline: Offline?
}

/// The one player of the app, which all windows share. It plays for one account at a time, see ``ownerAccountID``.
@Observable
class Player {
	@ObservationIgnored private var context: PlaybackContext?
	/// The account the queue belongs to. Other accounts' windows show that it plays, and take the player over when they change the queue.
	private(set) var ownerAccountID: StreamingAccount.ID?
	/// The account whose window the user acts in, asked when the queue changes
	@ObservationIgnored var actingContext: () -> PlaybackContext? = { nil }
	/// Called when the player binds to an account so per-account audio settings can be applied
	@ObservationIgnored var onBindAccount: ((StreamingAccount.ID) -> Void)?
	private var autoplayAfterAddNow: Bool
	
	private let avPlayer = AVPlayer()
	#if canImport(AppKit)
	@ObservationIgnored private let exclusiveEngine = ExclusiveAudioEngine()
	@ObservationIgnored private let exclusiveTrackCache = ExclusiveTrackCache()
	@ObservationIgnored private var isUsingExclusiveEngine = false
	@ObservationIgnored private var exclusiveTimePollTask: Task<Void, Never>?
	@ObservationIgnored private var exclusivePrefetchTask: Task<Void, Never>?
	@ObservationIgnored private var exclusiveTransitionTask: Task<Void, Never>?
	@ObservationIgnored private let sonosEngine = SonosPlaybackEngine()
	@ObservationIgnored private var isUsingSonosEngine = false
	@ObservationIgnored private var sonosPollTask: Task<Void, Never>?
	@ObservationIgnored private var sonosPlaybackTask: Task<Void, Never>?
	@ObservationIgnored private var sonosPositionSeconds: Double = 0
	@ObservationIgnored private var sonosDurationSeconds: Double = 0
	@ObservationIgnored private var sonosHasObservedPlaying = false
	@ObservationIgnored private var currentOfflineFileURL: URL?
	@ObservationIgnored private var currentPlaybackSource: PlaybackSource?
	@ObservationIgnored private var currentLoadedTrack: MediaTrack?
	#endif
	public let playbackInfo = PlaybackInfo()
	public let queueInfo = QueueInfo()
	public let audioDeviceManager = AudioDeviceManager()
	public let sonosManager = SonosManager()
	@ObservationIgnored private let nowPlaying: NowPlaying
	
	@ObservationIgnored private var timeObserverToken: Any?
	@ObservationIgnored private var lyricsTimeObserverToken: Any?
	@ObservationIgnored private var lyricsLineTimes: [Double] = []
	/// The track whose lyrics are followed, and the view that asked for it
	@ObservationIgnored private var lyricsTrackID: MediaID?
	@ObservationIgnored private var lyricsOwner: UUID?
	/// The track the player item plays, which lags behind the queue while its stream loads
	@ObservationIgnored private var currentItemTrackID: MediaID?
	
	@ObservationIgnored private var hardwareVolumePollTask: Task<Void, Never>?
	/// Whether Direct Mode muted the device through its own mute switch, which unmuting clears again
	@ObservationIgnored private var hasMutedDevice = false
	/// When the app last set the hardware volume, whose read back can differ slightly while the slider is dragged
	@ObservationIgnored private var lastHardwareVolumeWrite: ContinuousClock.Instant?
	@ObservationIgnored private var failedItems = 0
	// Incremented on every item change, so outdated async loads can be discarded
	@ObservationIgnored private var itemLoadID = 0
	@ObservationIgnored private var isFetchingStream = false
	@ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
	@ObservationIgnored private var timeControlStatusObservation: NSKeyValueObservation?
	@ObservationIgnored private var waitingReasonObservation: NSKeyValueObservation?
	
	private var currentAudioQuality: AudioQuality
	/// What Tidal says it delivers, if it does
	private var currentStreamQuality: AudioQuality?
	private var currentIsDolbyAtmos = false
	/// The format the current item plays in, as far as it's known: from Tidal or the offline file, else from the item once it's ready
	private(set) var currentStreamFormat = StreamFormat()
	private(set) var nextAudioQuality: AudioQuality
	private(set) var preferDolbyAtmos: Bool
	
	init(audioQuality: AudioQuality, preferDolbyAtmos: Bool = false, autoplayAfterAddNow: Bool = true) {
		self.currentAudioQuality = audioQuality
		self.nextAudioQuality = audioQuality
		self.preferDolbyAtmos = preferDolbyAtmos
		self.autoplayAfterAddNow = autoplayAfterAddNow
		self.nowPlaying = NowPlaying()
		
		timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: nil) { [weak self] _ in
			if let self {
				Task { @MainActor in
					self.playbackInfo.fraction = CGFloat(self.fraction())
					self.playbackInfo.playbackTimeInfo = self.playbackTimeInfo()
					// Boundary observers miss seeks, but this one also fires on every time jump
					self.updateActiveLyricsLine()
				}
			}
		}
		
		// Buffering after a seek or a stall also counts as loading
		timeControlStatusObservation = avPlayer.observe(\.timeControlStatus) { [weak self] _, _ in
			Task { @MainActor in
				self?.updateLoading()
			}
		}
		waitingReasonObservation = avPlayer.observe(\.reasonForWaitingToPlay) { [weak self] _, _ in
			Task { @MainActor in
				self?.updateLoading()
			}
		}
		
		playbackInfo.onVolumeChange = { [weak self] in self?.volumeChanged(to: $0) }
		playbackInfo.onMuteChange = { [weak self] _ in self?.applyVolume(unmutingDevice: true) }
		playbackInfo.onShuffleChange = { [weak self] in self?.shuffle(enabled: $0) }
		
		#if os(macOS)
		avPlayer.audioOutputDeviceUniqueID = audioDeviceManager.resolvedOutputDeviceUID
		exclusiveEngine.onTrackFinished = { [weak self] in
			self?.next()
		}
		exclusiveEngine.onOpeningChanged = { [weak self] in
			self?.updateLoading()
		}
		exclusiveEngine.onDeviceDisconnected = { [weak self] in
			guard let self else { return }
			self.stopExclusiveTimePolling()
			self.playbackInfo.playing = false
			self.audioDeviceManager.updateExclusiveEngineState(
				hogActive: false,
				integerMode: false,
				nonMixable: false,
				formatDescription: nil,
				error: "Audio device disconnected"
			)
			self.nowPlaying.update(playing: false, elapsed: self.currentPlaybackSeconds())
		}
		exclusiveEngine.onPlaybackFailed = { [weak self] error in
			guard let self, self.isUsingExclusiveEngine else { return }
			if self.audioDeviceManager.shouldUseExclusiveHAL && !self.currentIsDolbyAtmos {
				logger.error("Exclusive HAL playback interrupted: \(error.localizedDescription, privacy: .public)")
				self.failExclusivePlayback(error: error.localizedDescription)
			} else {
				logger.warning("Exclusive HAL playback interrupted, falling back to AVPlayer: \(error.localizedDescription, privacy: .public)")
				let resumePos = self.exclusiveEngine.currentTimeSeconds
				self.fallbackFromExclusiveToAVPlayer(
					atSeconds: resumePos,
					shouldPlay: self.playbackInfo.playing,
					error: error.localizedDescription
				)
			}
		}
		audioDeviceManager.onDeviceSelectionChange = { [weak self] _ in
			guard let self else { return }
			if self.sonosManager.selectedGroupID != nil {
				self.sonosManager.clearSelection()
			} else {
				self.handleAudioRouteOrModeChange()
			}
		}
		audioDeviceManager.onDirectModeChange = { [weak self] _ in
			self?.handleAudioRouteOrModeChange()
		}
		audioDeviceManager.onExclusiveModeChange = { [weak self] _ in
			self?.handleAudioRouteOrModeChange()
		}
		sonosManager.onSelectionChange = { [weak self] group in
			self?.handleSonosSelectionChange(group)
		}
		sonosManager.onGroupVolumeRefresh = { [weak self] volume in
			self?.adoptSonosVolume(volume)
		}
		sonosManager.onRoomVolumeChange = { [weak self] volume in
			guard let self else { return }
			playbackInfo.adoptDeviceVolume(volume)
			if volume > 0 {
				playbackInfo.isMuted = false
			}
		}
		startPollingHardwareVolume()
		#endif
		
		nowPlaying.register(NowPlaying.Commands(
			play: { [weak self] in self?.play() },
			pause: { [weak self] in self?.pause() },
			togglePlay: { [weak self] in self?.togglePlay() },
			next: { [weak self] in self?.next() },
			previous: { [weak self] in self?.previous() },
			seek: { [weak self] in self?.seek(toSeconds: $0) }
		))
	}
	
	@MainActor
	deinit {
		if let token = timeObserverToken {
			avPlayer.removeTimeObserver(token)
			timeObserverToken = nil
		}
		if let token = lyricsTimeObserverToken {
			avPlayer.removeTimeObserver(token)
			lyricsTimeObserverToken = nil
		}
		hardwareVolumePollTask?.cancel()
		#if canImport(AppKit)
		exclusiveTimePollTask?.cancel()
		exclusivePrefetchTask?.cancel()
		exclusiveTransitionTask?.cancel()
		exclusiveEngine.stopAndRelease()
		#endif
	}
	
	/// Highlights the line of the current track's synced lyrics that is sung, while the lyrics are visible.
	/// `owner` identifies the view, so one that disappears after another took over doesn't stop it.
	func followLyrics(ofTrack trackID: MediaID, lineTimes: [Double], owner: UUID) {
		guard queueInfo.currentItem?.id == trackID, !lineTimes.isEmpty else {
			stopFollowingLyrics(owner: owner)
			return
		}
		lyricsOwner = owner
		lyricsTrackID = trackID
		lyricsLineTimes = lineTimes
		updateLyricsTimeObserver()
	}
	
	func stopFollowingLyrics(owner: UUID) {
		guard lyricsOwner == owner else {
			return
		}
		resetLyricsFollowing()
	}
	
	private func resetLyricsFollowing() {
		lyricsOwner = nil
		lyricsTrackID = nil
		lyricsLineTimes = []
		updateLyricsTimeObserver()
	}
	
	// A boundary observer fires exactly when a line starts, instead of polling the time
	private func updateLyricsTimeObserver() {
		if let token = lyricsTimeObserverToken {
			avPlayer.removeTimeObserver(token)
			lyricsTimeObserverToken = nil
		}
		guard lyricsTrackID != nil, !lyricsLineTimes.isEmpty else {
			playbackInfo.activeLyricsLine = nil
			return
		}
		let times = lyricsLineTimes.map { NSValue(time: CMTime(seconds: $0, preferredTimescale: 600)) }
		lyricsTimeObserverToken = avPlayer.addBoundaryTimeObserver(forTimes: times, queue: nil) { [weak self] in
			Task { @MainActor in
				self?.updateActiveLyricsLine()
			}
		}
		updateActiveLyricsLine()
	}
	
	private func updateActiveLyricsLine() {
		guard let lyricsTrackID else {
			return
		}
		var activeLine: Int?
		// Until the track's own item is in place, the time is still the previous track's
		if currentItemTrackID == lyricsTrackID {
			// The boundary observer can fire marginally before the line's start time
			let seconds = currentPlaybackSeconds() + 0.05
			activeLine = lyricsLineTimes.lastIndex { $0 <= seconds }
		}
		if activeLine != playbackInfo.activeLyricsLine {
			playbackInfo.activeLyricsLine = activeLine
		}
	}
	
	func setAudioQuality(to audioQuality: AudioQuality) {
		nextAudioQuality = audioQuality
	}
	
	func setPreferDolbyAtmos(to preferDolbyAtmos: Bool) {
		self.preferDolbyAtmos = preferDolbyAtmos
	}
	
	func play() {
		if !queueInfo.queue.isEmpty {
			if isFetchingStream {
				playbackInfo.playing = true
				queueInfo.addToHistory(track: queueInfo.queue[queueInfo.currentIndex])
				return
			}
			#if canImport(AppKit)
			if isUsingSonosEngine, let group = sonosManager.activeGroup {
				playbackInfo.playing = true
				sonosManager.transportStatus = "Playing"
				nowPlaying.update(playing: true, elapsed: sonosPositionSeconds)
				queueInfo.addToHistory(track: queueInfo.queue[queueInfo.currentIndex])
				sonosPlaybackTask?.cancel()
				sonosPlaybackTask = Task { [weak self] in
					guard let self else { return }
					do {
						try await self.sonosEngine.play(on: group)
						await MainActor.run {
							self.startSonosTimePolling()
						}
					} catch {
						logger.error("Sonos resume failed: \(error.localizedDescription, privacy: .public)")
						await MainActor.run {
							self.sonosManager.transportStatus = "Error: \(error.localizedDescription)"
							self.playbackInfo.playing = false
						}
					}
				}
				return
			}
			if sonosManager.activeGroup != nil {
				playbackInfo.playing = true
				queueInfo.addToHistory(track: queueInfo.queue[queueInfo.currentIndex])
				avSetItem(from: queueInfo.queue[queueInfo.currentIndex])
				return
			}
			if isUsingExclusiveEngine {
				playbackInfo.playing = true
				nowPlaying.update(playing: true, elapsed: currentPlaybackSeconds())
				queueInfo.addToHistory(track: queueInfo.queue[queueInfo.currentIndex])
				let resumeLoadID = itemLoadID
				exclusiveTransitionTask?.cancel()
				exclusiveTransitionTask = Task { [weak self] in
					guard let self, resumeLoadID == self.itemLoadID else { return }
					do {
						if let session = try await self.exclusiveEngine.play() {
							guard resumeLoadID == self.itemLoadID else { return }
							self.audioDeviceManager.updateExclusiveEngineState(
								hogActive: self.exclusiveEngine.isHogActive,
								integerMode: session.isIntegerMode,
								nonMixable: session.isNonMixable,
								formatDescription: session.formatDescription,
								error: nil
							)
							self.startExclusiveTimePolling()
							self.unmuteDeviceForExclusivePlayback()
						} else if self.audioDeviceManager.shouldUseExclusiveHAL && !self.currentIsDolbyAtmos {
							guard resumeLoadID == self.itemLoadID else { return }
							self.isUsingExclusiveEngine = false
							self.handleAudioRouteOrModeChange()
						}
					} catch ExclusiveAudioEngine.EngineError.superseded {
						// A newer play, pause or track change took over and handles the state itself
						return
					} catch {
						guard resumeLoadID == self.itemLoadID else { return }
						if self.audioDeviceManager.shouldUseExclusiveHAL && !self.currentIsDolbyAtmos {
							logger.error("Exclusive HAL resume failed: \(error.localizedDescription, privacy: .public)")
							self.failExclusivePlayback(error: error.localizedDescription)
						} else {
							logger.warning("Exclusive HAL resume failed, falling back to AVPlayer: \(error.localizedDescription, privacy: .public)")
							let resumePos = self.exclusiveEngine.currentTimeSeconds
							self.fallbackFromExclusiveToAVPlayer(atSeconds: resumePos, shouldPlay: self.playbackInfo.playing, error: error.localizedDescription)
						}
					}
				}
				return
			}
			if audioDeviceManager.shouldUseExclusiveHAL && !currentIsDolbyAtmos {
				guard audioDeviceManager.activeDevice != nil else {
					failExclusivePlayback(error: "No exclusive audio output device available")
					return
				}
				playbackInfo.playing = true
				queueInfo.addToHistory(track: queueInfo.queue[queueInfo.currentIndex])
				if currentLoadedTrack != nil {
					handleAudioRouteOrModeChange()
				} else {
					avSetItem(from: queueInfo.queue[queueInfo.currentIndex])
				}
				return
			}
			#endif
//			print("Play: \(playbackInfo.queue[playbackInfo.currentIndex].track.title)")
			audioDeviceManager.updatePlaybackState(isPlaying: true)
			avPlayer.play()
			playbackInfo.playing = true
			nowPlaying.update(playing: true, elapsed: avPlayer.currentTime().seconds)
			queueInfo.addToHistory(track: queueInfo.queue[queueInfo.currentIndex])
		}
	}
	
	func play(atIndex: Int) {
		if queueInfo.queue.count > atIndex {
			queueInfo.currentIndex = atIndex
			avSetItem(from: queueInfo.queue[queueInfo.currentIndex])
			play()
		}
	}
	
	func pause() {
		#if canImport(AppKit)
		sonosPlaybackTask?.cancel()
		sonosPlaybackTask = nil
		if isUsingSonosEngine {
			stopSonosTimePolling()
			playbackInfo.playing = false
			sonosManager.transportStatus = "Paused"
			nowPlaying.update(playing: false, elapsed: sonosPositionSeconds)
			if let group = sonosManager.activeGroup {
				Task { [sonosEngine] in
					try? await sonosEngine.pause(on: group)
				}
			}
			return
		}
		exclusiveTransitionTask?.cancel()
		exclusiveTransitionTask = nil
		if isUsingExclusiveEngine {
			exclusiveEngine.pause()
			stopExclusiveTimePolling()
			playbackInfo.playing = false
			audioDeviceManager.updateExclusiveEngineState(
				hogActive: false,
				integerMode: false,
				nonMixable: false,
				formatDescription: exclusiveEngine.activeSession?.formatDescription,
				error: nil
			)
			nowPlaying.update(playing: false, elapsed: exclusiveEngine.currentTimeSeconds)
			return
		}
		if isFetchingStream && avPlayer.currentItem == nil {
			isFetchingStream = false
			updateLoading()
		}
		if exclusiveEngine.isLoaded {
			// An exclusive load is negotiating the device: it finishes paused, keeping the file loaded
			exclusiveEngine.pause()
			audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: nil)
		} else if exclusiveEngine.isHogActive {
			// Hog mode held across a track change that is still loading: other apps get the device while paused
			exclusiveEngine.stopAndRelease()
			audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: nil)
		}
		#endif
		avPlayer.pause()
		playbackInfo.playing = false
		audioDeviceManager.updatePlaybackState(isPlaying: false)
		nowPlaying.update(playing: false, elapsed: avPlayer.currentTime().seconds)
	}
	
	func togglePlay() {
		if playbackInfo.playing {
			pause()
		} else {
			play()
		}
	}
	
	func stop() {
		pause()
		seek(to: 0)
	}
	
	#if canImport(AppKit)
	/// Opens a video in a window of its own and pauses the music. Returns false if it can't be played.
	@discardableResult
	func play(video: MediaVideo) async -> Bool {
		logger.debug("Play Video: \(video.title)")
		claimForActingAccount()
		var url = await context?.offline?.url(forVideo: video.id)
		if url == nil, let service = context?.streaming.service(owning: video.id) {
			url = try? await service.videoURL(for: video.id)
		}
		guard let url else {
			logger.error("No URL to play video \(video.id)")
			return false
		}
		pause()
		let controller = VideoPlayerController(videoUrl: url, volume: playbackInfo.volume)
		controller.window?.title = "\(video.title) - \(video.artists.map(\.name).joined(separator: ", "))"
		controller.showWindow(nil)
		return true
	}
	#endif
	
	func previous() {
		if currentPlaybackSeconds() >= 3 || queueInfo.currentIndex == 0 {
			seek(toSeconds: 0)
			if queueInfo.currentIndex == 0 && !queueInfo.queue[queueInfo.currentIndex].isPlayable {
				logger.error("Not possible to stream \(self.queueInfo.queue[self.queueInfo.currentIndex].title)")
				pause()
				next()
			}
			return
		}
		
		queueInfo.currentIndex -= 1
		if queueInfo.queue[queueInfo.currentIndex].isPlayable {
//			print("previous(): \(playbackInfo.currentIndex) - \(playbackInfo.queue.count)")
			avSetItem(from: queueInfo.queue[queueInfo.currentIndex])
//			print("previous() done")
		} else {
			logger.error("Not possible to stream \(self.queueInfo.queue[self.queueInfo.currentIndex].title)")
			previous()
		}
	}
	
	func next() {
		if playbackInfo.repeatState == .single {
			seek(to: 0)
			return
		}
		
		if queueInfo.currentIndex >= queueInfo.queue.count - 1 {
//			print("next(): \(playbackInfo.currentIndex) Last - \(playbackInfo.queue.count)")
			if playbackInfo.repeatState == .all {
				queueInfo.currentIndex = 0
			} else {
				pause()
				seek(to: 0)
				return
			}
		} else {
			queueInfo.currentIndex += 1
		}
		if queueInfo.queue[queueInfo.currentIndex].isPlayable {
//			print("next(): \(playbackInfo.currentIndex) - \(queueCount())")
			avSetItem(from: queueInfo.queue[queueInfo.currentIndex])
		} else {
			logger.error("Not possible to stream \(self.queueInfo.queue[self.queueInfo.currentIndex].title)")
			next()
		}
		
		if playbackInfo.pauseAfter {
			pause()
		}
	}
	
	private func shuffle(enabled: Bool) {
		if queueInfo.queue.isEmpty {
			return
		}
		if enabled {
			queueInfo.nonShuffledQueue = queueInfo.queue
			queueInfo.queue = queueInfo.queue[0...queueInfo.currentIndex] +
				Array(queueInfo.queue[queueInfo.currentIndex + 1..<queueInfo.queue.count])
					.shuffledByWork(continuing: queueInfo.queue[queueInfo.currentIndex])
		} else {
			if let i = queueInfo.nonShuffledQueue.firstIndex(where: { $0 == queueInfo.queue[queueInfo.currentIndex] }) {
				queueInfo.queue = queueInfo.nonShuffledQueue
				queueInfo.currentIndex = i
			}
		}
	}
	
	func seek(to percentage: Double) {
		guard let totalDuration = currentDurationSeconds(), !totalDuration.isNaN, totalDuration > 0 else {
			return
		}
		seek(toSeconds: percentage * totalDuration)
	}
	
	func seek(toSeconds seconds: Double) {
		// While a new track loads, the current item is still the previous one, or its duration is unknown
		guard playbackInfo.seekable else {
			return
		}
		#if canImport(AppKit)
		if isUsingSonosEngine, let group = sonosManager.activeGroup {
			sonosPositionSeconds = seconds
			playbackInfo.fraction = CGFloat(fraction())
			playbackInfo.playbackTimeInfo = playbackTimeInfo()
			updateActiveLyricsLine()
			nowPlaying.update(playing: playbackInfo.playing, elapsed: seconds)
			Task { [sonosEngine] in
				try? await sonosEngine.seek(to: seconds, on: group)
			}
			return
		}
		if isUsingExclusiveEngine {
			guard !exclusiveEngine.isOpening else { return }
			exclusiveEngine.seek(toSeconds: seconds)
			playbackInfo.fraction = CGFloat(fraction())
			playbackInfo.playbackTimeInfo = playbackTimeInfo()
			updateActiveLyricsLine()
			nowPlaying.update(playing: playbackInfo.playing, elapsed: seconds)
			return
		}
		#endif
		// Without zero tolerance, the audio can land off the reported time, which offsets the synced lyrics
		avPlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
			Task { @MainActor in
				self?.updateActiveLyricsLine()
			}
		}
		nowPlaying.update(playing: playbackInfo.playing, elapsed: seconds)
	}
	
	private func avSetItem(from track: MediaTrack) {
		itemLoadID += 1
		let loadID = itemLoadID
		avPlayer.pause()
		#if canImport(AppKit)
		sonosPlaybackTask?.cancel()
		sonosPlaybackTask = nil
		stopSonosTimePolling()
		isUsingSonosEngine = false
		sonosHasObservedPlaying = false
		sonosPositionSeconds = 0
		sonosDurationSeconds = track.duration
		exclusiveTransitionTask?.cancel()
		exclusivePrefetchTask?.cancel()
		stopExclusiveTimePolling()
		if audioDeviceManager.shouldUseExclusiveHAL {
			// Hold on to the device while the next track loads, so the system mixer can't take it back in between
			exclusiveEngine.stopKeepingDevice()
		} else {
			exclusiveEngine.stopAndRelease()
		}
		isUsingExclusiveEngine = false
		audioDeviceManager.updateExclusiveEngineState(hogActive: exclusiveEngine.isHogActive, integerMode: false, formatDescription: nil, error: nil)
		#endif
		// The lyrics view follows the new track's lyrics itself once it has them. The same track again keeps its lyrics.
		if lyricsTrackID != track.id {
			resetLyricsFollowing()
		}
		isFetchingStream = true
		itemStatusObservation = nil
		playbackInfo.seekable = false
		// The previous track's position would otherwise stay up while the new one loads
		playbackInfo.fraction = 0
		playbackInfo.playbackTimeInfo = "0:00 / \(secondsToHoursMinutesSecondsString(seconds: Int(track.duration.rounded())))"
		updateLoading()
		Task {
			await avSetItemAsync(from: track, loadID: loadID)
		}
	}
	
	private func avSetItemAsync(from track: MediaTrack, loadID: Int) async {
//		print("avSetItem(): \(track.title)")
		guard loadID == itemLoadID else {
			return
		}
		
		func skip() {
			// The previous item stays current if nothing else gets loaded
			isFetchingStream = false
			playbackInfo.seekable = currentDurationSeconds() != nil
			updateLoading()
			failedItems += 1
			if failedItems == queueInfo.queue.count {
				clearQueue()
			} else {
				next()
			}
		}
		
		if !track.isPlayable {
			skip()
			return
		}
		
		// Otherwise seeking in a progressive stream only estimates the position
		let assetOptions = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
		let asset: AVURLAsset
		let isDolbyAtmos: Bool
		var streamQuality: AudioQuality?
		var streamFormat = StreamFormat()
		var resolvedOfflineURL: URL?
		var resolvedPlaybackSource: PlaybackSource?
		if let offlineStream = await context?.offline?.stream(forTrack: track.id) {
			resolvedOfflineURL = offlineStream.url
			asset = AVURLAsset(url: offlineStream.url, options: assetOptions)
			isDolbyAtmos = offlineStream.isDolbyAtmos
			// A local file's header is read right away
			streamFormat = await Self.audioFormat(of: asset)
			logger.debug("Play \(track.title) from offline URL\(offlineStream.isDolbyAtmos ? " (Dolby Atmos)" : ""): \(offlineStream.url)")
		} else {
			if let stream = await playbackSource(for: track) {
				resolvedPlaybackSource = stream
				// DASH streams only play through the asset the library makes
				asset = stream.makeAsset(assetOptions)
				isDolbyAtmos = stream.isSpatialAudio
				streamQuality = stream.deliveredQuality.map { AudioQuality($0) }
				if stream.url.isFileURL {
					// A provider's local file, like a song of the Music library, whose header is read right away
					streamFormat = await Self.audioFormat(of: asset)
				} else {
					streamFormat = StreamFormat(
						sampleRate: stream.sampleRate,
						bitDepth: stream.bitDepth,
						codec: stream.isSpatialAudio ? "Dolby Atmos" : (stream.pathExtension == "flac" ? "FLAC" : "AAC")
					)
				}
				logger.debug("Play \(track.title) from \(stream.url.isFileURL ? "file" : "online") URL\(stream.isSpatialAudio ? " (Dolby Atmos)" : ""): \(stream.url)")
			} else {
				guard loadID == itemLoadID else {
					return
				}
				logger.error("No URL so skipping \(track.title)")
				skip()
				return
			}
		}
		// Another item was requested while this one was loading
		guard loadID == itemLoadID else {
			return
		}
		failedItems = 0
		
		currentAudioQuality = nextAudioQuality
		currentStreamQuality = streamQuality
		currentIsDolbyAtmos = isDolbyAtmos
		streamFormat.trackID = track.id
		if isDolbyAtmos {
			streamFormat.codec = "Dolby Atmos"
		}
		currentStreamFormat = streamFormat
		
		#if canImport(AppKit)
		currentOfflineFileURL = resolvedOfflineURL
		currentPlaybackSource = resolvedPlaybackSource
		currentLoadedTrack = track
		
		if let sonosGroup = sonosManager.activeGroup {
			await startSonosPlayback(
				track: track,
				offlineURL: resolvedOfflineURL,
				source: resolvedPlaybackSource,
				group: sonosGroup,
				startAt: 0,
				startPlaying: playbackInfo.playing,
				loadID: loadID
			)
			return
		}
		
		if audioDeviceManager.shouldUseExclusiveHAL && !isDolbyAtmos {
			guard let device = audioDeviceManager.activeDevice else {
				failExclusivePlayback(error: "No exclusive audio output device available")
				return
			}
			let startedExclusive = await startExclusivePlayback(
				track: track,
				offlineURL: resolvedOfflineURL,
				source: resolvedPlaybackSource,
				streamFormat: streamFormat,
				device: device,
				startAt: 0,
				startPlaying: playbackInfo.playing,
				loadID: loadID
			)
			guard loadID == itemLoadID else {
				return
			}
			if !startedExclusive {
				let errorMessage = audioDeviceManager.exclusiveModeError ?? "CoreAudio exclusive playback unavailable"
				failExclusivePlayback(error: errorMessage)
			}
			return
		}
		// AVPlayer plays this one (Dolby Atmos, or exclusive mode is off), so give the device back to the system mixer
		if exclusiveEngine.isHogActive {
			exclusiveEngine.stopAndRelease()
			audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: nil)
		}
		#endif
		
		// Switch the device before the new item starts rendering, which avoids a glitch at the start of the track
		if streamFormat.sampleRate != nil {
			prepareAudioDevice(for: streamFormat)
		}
		
		NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
		
		let item = AVPlayerItem(asset: asset)
		NotificationCenter.default.addObserver(self, selector: #selector(self.playerDidFinishPlaying(sender:)), name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: item)
		avPlayer.replaceCurrentItem(with: item)
		#if canImport(AppKit)
		Task { await TrackpadBass.shared.attach(to: item) }
		#endif
		currentItemTrackID = track.id
		// The time starts over, which the periodic observer only notices a second later
		if lyricsTrackID == track.id {
			updateLyricsTimeObserver()
		}
		isFetchingStream = false
		updateLoading()
		observeReadiness(of: item)
		
		nowPlaying.update(track: track, artworkURL: artworkURL(for: track))
		if playbackInfo.playing {
			play()
		} else {
			nowPlaying.update(playing: false, elapsed: 0)
		}
	}
	
	/// Resolves the track's stream through the service that owns it
	private func playbackSource(for track: MediaTrack, quality: AudioQuality? = nil) async -> PlaybackSource? {
		guard let service = context?.streaming.service(owning: track.id) else { return nil }
		do {
			return try await service.playbackSource(
				for: track.id,
				quality: AudioQualityTier(quality ?? nextAudioQuality),
				preferSpatialAudio: preferDolbyAtmos && service.supports(.spatialAudio)
			)
		} catch {
			logger.error("No stream for \(track.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
			return nil
		}
	}
	
	/// The track's cover for the system's Now Playing info
	private func artworkURL(for track: MediaTrack) -> URL? {
		guard let artwork = track.album?.artwork else { return nil }
		return context?.streaming.service(owning: track.id)?.artworkURL(for: artwork, size: 640)
	}
	
	// The duration, and with it seeking, is only available once the item is ready
	private func observeReadiness(of item: AVPlayerItem) {
		itemStatusObservation = item.observe(\.status, options: [.initial]) { [weak self] item, _ in
			let itemID = ObjectIdentifier(item)
			let ready = item.status == .readyToPlay
			Task { @MainActor in
				guard let self, let currentItem = self.avPlayer.currentItem, ObjectIdentifier(currentItem) == itemID else {
					return
				}
				self.playbackInfo.seekable = ready
				if ready {
					await self.syncAudioDeviceToItem(item)
				}
			}
		}
	}
	
	/// Matches the output device to the item once it's ready, filling in what wasn't known of its format before
	private func syncAudioDeviceToItem(_ item: AVPlayerItem) async {
		var format = currentStreamFormat
		// Online streams often tell the sample rate but not the bit depth
		if format.sampleRate == nil || format.bitDepth == nil {
			var detected = await Self.audioFormat(of: item.asset)
			if detected.sampleRate == nil {
				// HLS assets, like the ones DASH streams play through, have no tracks, but the player item's tracks do
				detected = await Self.audioFormat(of: item)
			}
			// Another item became current in the meantime
			guard let currentItem = avPlayer.currentItem, currentItem === item else {
				return
			}
			format.sampleRate = format.sampleRate ?? detected.sampleRate
			if format.bitDepth == nil {
				format.bitDepth = detected.bitDepth
				format.isFloat = detected.isFloat
			}
			format.codec = format.codec ?? detected.codec
			currentStreamFormat = format
		}
		prepareAudioDevice(for: format)
	}
	
	private func resolvedBitDepth(for format: StreamFormat) -> Int {
		if let bitDepth = format.bitDepth {
			return bitDepth
		}
		// Lossy streams decode to at least 16 bit, and Max is Hi-Res
		let quality = currentStreamQuality ?? currentAudioQuality
		return quality == .max && !currentIsDolbyAtmos ? 24 : 16
	}
	
	private func prepareAudioDevice(for format: StreamFormat) {
		audioDeviceManager.prepareForPlayback(
			streamSampleRate: format.sampleRate,
			streamBitDepth: resolvedBitDepth(for: format),
			isPlaying: playbackInfo.playing
		)
	}
	
	nonisolated struct StreamFormat: Equatable, Sendable {
		/// In Hz
		var sampleRate: Double?
		/// Nil for lossy formats, or if it isn't known
		var bitDepth: Int?
		/// Whether the samples are floating point, which only uncompressed PCM can be
		var isFloat = false
		/// Like FLAC or AAC
		var codec: String?
		/// The track the format belongs to
		var trackID: MediaID?
	}
	
	nonisolated private static func audioFormat(of asset: AVAsset) async -> StreamFormat {
		guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
			  let descriptions = try? await track.load(.formatDescriptions) else {
			return StreamFormat()
		}
		return audioFormat(from: descriptions)
	}
	
	private static func audioFormat(of item: AVPlayerItem) async -> StreamFormat {
		for playerItemTrack in item.tracks {
			guard let assetTrack = playerItemTrack.assetTrack, assetTrack.mediaType == .audio,
				  let descriptions = try? await assetTrack.load(.formatDescriptions) else {
				continue
			}
			let format = audioFormat(from: descriptions)
			if format.sampleRate != nil {
				return format
			}
		}
		return StreamFormat()
	}
	
	nonisolated private static func audioFormat(from descriptions: [CMFormatDescription]) -> StreamFormat {
		guard let description = descriptions.first,
			  let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else {
			return StreamFormat()
		}
		var format = StreamFormat()
		switch asbd.mFormatID {
		case kAudioFormatFLAC: format.codec = "FLAC"
		case kAudioFormatAppleLossless: format.codec = "ALAC"
		case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: format.codec = "AAC"
		case kAudioFormatEnhancedAC3: format.codec = "E-AC-3"
		case kAudioFormatLinearPCM: format.codec = "PCM"
		default: break
		}
		if asbd.mSampleRate > 0 {
			format.sampleRate = asbd.mSampleRate
		}
		if asbd.mBitsPerChannel > 0 {
			format.bitDepth = Int(asbd.mBitsPerChannel)
			format.isFloat = asbd.mFormatID == kAudioFormatLinearPCM && (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
		} else if asbd.mFormatID == kAudioFormatFLAC || asbd.mFormatID == kAudioFormatAppleLossless {
			// Compressed formats have no bits per channel, but lossless ones put the source's bit depth in the flags
			switch asbd.mFormatFlags {
			case kAppleLosslessFormatFlag_16BitSourceData: format.bitDepth = 16
			case kAppleLosslessFormatFlag_20BitSourceData: format.bitDepth = 20
			case kAppleLosslessFormatFlag_24BitSourceData: format.bitDepth = 24
			case kAppleLosslessFormatFlag_32BitSourceData: format.bitDepth = 32
			default: break
			}
		}
		return format
	}
	
	private func updateLoading() {
		let isBuffering: Bool
		#if canImport(AppKit)
		if isUsingSonosEngine {
			isBuffering = false
		} else if isUsingExclusiveEngine {
			isBuffering = exclusiveEngine.isOpening
		} else {
			isBuffering = avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
				&& avPlayer.reasonForWaitingToPlay != .noItemToPlay
		}
		#else
		isBuffering = avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
			&& avPlayer.reasonForWaitingToPlay != .noItemToPlay
		#endif
		let loading = isFetchingStream || isBuffering
		if loading != playbackInfo.loading {
			playbackInfo.loading = loading
		}
	}
	
	private func clearItem() {
		#if canImport(AppKit)
		sonosPlaybackTask?.cancel()
		sonosPlaybackTask = nil
		stopSonosTimePolling()
		if isUsingSonosEngine, let group = sonosManager.activeGroup {
			Task { [sonosEngine] in
				try? await sonosEngine.stop(on: group)
			}
		}
		isUsingSonosEngine = false
		sonosHasObservedPlaying = false
		sonosPositionSeconds = 0
		sonosDurationSeconds = 0
		sonosManager.transportStatus = "Idle"
		exclusiveTransitionTask?.cancel()
		exclusivePrefetchTask?.cancel()
		stopExclusiveTimePolling()
		exclusiveEngine.stopAndRelease()
		isUsingExclusiveEngine = false
		currentOfflineFileURL = nil
		currentPlaybackSource = nil
		currentLoadedTrack = nil
		#endif
		avPlayer.replaceCurrentItem(with: nil)
		currentItemTrackID = nil
		currentStreamFormat = StreamFormat()
		updateActiveLyricsLine()
		isFetchingStream = false
		itemStatusObservation = nil
		playbackInfo.seekable = false
		audioDeviceManager.releaseHogMode()
		updateLoading()
	}
	
	@objc private func playerDidFinishPlaying(sender: Notification) {
//		print("Song finished playing")
		next()
	}
	
	/// Plays for `context` from now on
	func bind(to context: PlaybackContext) {
		self.context = context
		let changedAccount = ownerAccountID != context.accountID
		ownerAccountID = context.accountID
		if changedAccount {
			onBindAccount?(context.accountID)
		}
	}
	
	/// Stops and forgets the queue if it belongs to `accountID`, e.g. as the account is removed
	func release(_ accountID: StreamingAccount.ID) {
		guard ownerAccountID == accountID else { return }
		clearQueue()
		queueInfo.history.removeAll()
		context = nil
		ownerAccountID = nil
	}
	
	/// Hands the player to `context`'s account. The queue of another account doesn't carry over, as its items only play with that account.
	func claim(for context: PlaybackContext) {
		guard context.accountID != ownerAccountID else { return }
		if ownerAccountID != nil {
			clearQueue()
			queueInfo.history.removeAll()
		}
		bind(to: context)
	}
	
	/// Hands the player to the account whose window acts
	private func claimForActingAccount() {
		if let acting = actingContext() {
			claim(for: acting)
		}
	}
	
	/// Adds the tracks the lists load, in their order and at once, so Now plays the first and Next keeps their order
	private func add(trackLists: [() async -> [MediaTrack]?], _ when: When) {
		Task {
			var tracks: [MediaTrack] = []
			for trackList in trackLists {
				tracks += await trackList() ?? []
			}
			if !tracks.isEmpty {
				add(tracks: tracks, when)
			} else if when == .now {
				clearQueue()
			}
		}
	}
	
	/// The service of the account the player plays for, which owns the items its window shows
	private var service: (any StreamingService)? {
		context.flatMap { $0.streaming.services.first }
	}
	
	/// Adds the tracks of the playlists, in their order. Videos are left out, as they open in a window of their own.
	func add(playlists: [MediaPlaylist], _ when: When) {
		claimForActingAccount()
		guard let context, let service else { return }
		add(trackLists: playlists.map { playlist in
			{
				if let items = try? await service.playlistItems(playlist.id) {
					return items.compactMap(\.item.track)
				}
				return await context.offline?.getItems(forPlaylist: playlist.id)?.compactMap(\.item.track)
			}
		}, when)
	}
	
	func add(playlist: MediaPlaylist, _ when: When) {
		add(playlists: [playlist], when)
	}
	
	/// Adds the tracks of the albums, in their order
	func add(albums: [MediaAlbum], _ when: When) {
		claimForActingAccount()
		guard let context, let service else { return }
		add(trackLists: albums.map { album in
			{
				if let tracks = try? await service.albumTracks(album.id) {
					return tracks
				}
				return await context.offline?.getTracks(forAlbum: album.id)
			}
		}, when)
	}
	
	func add(album: MediaAlbum, _ when: When) {
		add(albums: [album], when)
	}
	
	/// Adds the top tracks of the artists, in their order
	func add(artists: [MediaArtist], _ when: When) {
		claimForActingAccount()
		guard let service else { return }
		add(trackLists: artists.map { artist in
			{ try? await service.artistTopTracks(artist.id) }
		}, when)
	}
	
	func add(artist: MediaArtist, _ when: When) {
		add(artists: [artist], when)
	}
	
	/// Adds the tracks of the mixes, in their order
	func add(mixes: [MediaMix], _ when: When) {
		claimForActingAccount()
		guard let service else { return }
		add(trackLists: mixes.map { mix in
			{ try? await service.mixTracks(mix.id) }
		}, when)
	}
	
	func add(track: MediaTrack, _ when: When) {
		add(tracks: [track], when)
	}
	
	enum When {
		case now
		case next
		case last
	}
	
	func add(tracks: [MediaTrack], _ when: When, playAt index: Int = 0) {
		add(items: tracks, when, playAt: index)
	}
	
	private func add(items tracks: [MediaTrack], _ when: When, playAt index: Int) {
		claimForActingAccount()
		let unavailableCount = tracks[0..<index].filter { !$0.isPlayable }.count
		let newIndex = index - unavailableCount
		logger.debug("New Index: \(newIndex), index: \(index), \(unavailableCount)")
		
		let tracks = tracks.filter(\.isPlayable)
		if when == .now {
			addNow(tracks: tracks, playAt: newIndex)
			play(atIndex: newIndex)
		} else if when == .next {
			addNext(tracks: tracks)
		} else {
			addLast(tracks: tracks)
		}
	}
	
	// playAt is only important when in Shuffle, so only items after the one at the index are shuffled.
	private func addNow(tracks: [MediaTrack], playAt index: Int) {
//		print("addNow(): \(tracks.count)")
		if tracks.isEmpty {
			return
		}
		
		let wasPlaying = playbackInfo.playing
		clearQueue()
		if playbackInfo.shuffle {
			addLast(tracks: Array(tracks[0...index]))
			if index + 1 < tracks.count {
				addLast(tracks: Array(tracks[index + 1..<tracks.count]).shuffledByWork(continuing: tracks[index]))
			}
			queueInfo.nonShuffledQueue = tracks
		} else {
			addLast(tracks: tracks)
		}
		if wasPlaying {
			play()
		}
//		print("addNow() finished. Items in Queue: \(playbackInfo.queue.count)")
	}
	
	private func addNext(tracks: [MediaTrack]) {
//		print("addNext(): \(tracks.count)")
		if tracks.isEmpty {
			return
		}
		// Insert after the current track in the non-shuffled order too, as currentIndex refers to the shuffled queue
		let nonShuffledIndex: Int
		if let current = queueInfo.currentItem,
		   let i = queueInfo.nonShuffledQueue.firstIndex(of: current) {
			nonShuffledIndex = i + 1
		} else {
			nonShuffledIndex = queueInfo.nonShuffledQueue.count
		}
		queueInfo.nonShuffledQueue.insert(contentsOf: tracks, at: nonShuffledIndex)
		let newQueueItems = tracks
		if queueInfo.queue.isEmpty {
			queueInfo.queue.insert(contentsOf: newQueueItems, at: queueInfo.currentIndex)
			avSetItem(from: queueInfo.queue[0])
		} else {
			queueInfo.queue.insert(contentsOf: newQueueItems, at: queueInfo.currentIndex + 1)
		}
//		print("addNext() finished. Items in Queue: \(queueInfo.queue.count)")
	}
	
	private func addLast(tracks: [MediaTrack]) {
//		print("addLast(): \(tracks.count)")
		if tracks.isEmpty {
			return
		}
		let wasEmtpy = queueInfo.queue.isEmpty
		
		queueInfo.nonShuffledQueue.append(contentsOf: tracks)
		
		let newQueueItems = tracks
		queueInfo.queue.append(contentsOf: newQueueItems)
		if wasEmtpy {
			avSetItem(from: queueInfo.queue[queueInfo.currentIndex])
		}
//		print("addLast() finished. Items in Queue: \(queueInfo.queue.count)")
	}
	
	func removeTrack(atIndex: Int) {
		if playbackInfo.shuffle {
			guard let nonShuffledIndex = queueInfo.nonShuffledQueue.firstIndex(of: queueInfo.queue[atIndex]) else {
				logger.error("removeTrack():queueInfo.nonShuffledQueue.firstIndex is nil")
				return
			}
			queueInfo.nonShuffledQueue.remove(at: nonShuffledIndex)
		} else {
			queueInfo.nonShuffledQueue.remove(at: atIndex)
		}
		queueInfo.queue.remove(at: atIndex)
		let removedCurrent = atIndex == queueInfo.currentIndex
		
		// Removed the current track while it was last in the queue
		if queueInfo.currentIndex >= queueInfo.queue.count {
			queueInfo.currentIndex = max(queueInfo.queue.count - 1, 0)
		}
		
		if removedCurrent {
			if !queueInfo.queue.isEmpty {
				avSetItem(from: queueInfo.queue[queueInfo.currentIndex])
			} else {
				clearItem()
				nowPlaying.clear()
			}
		}
		
		if atIndex < queueInfo.currentIndex {
			queueInfo.currentIndex -= 1
		}
	}
	
	func clearQueue(leavingCurrent: Bool = false) {
		if leavingCurrent {
			guard let current = queueInfo.currentItem else {
				clearQueue()
				return
			}
			queueInfo.queue = [current]
			queueInfo.currentIndex = 0
			queueInfo.nonShuffledQueue = queueInfo.queue
		} else {
			itemLoadID += 1
			avPlayer.pause()
			playbackInfo.playing = false
			queueInfo.currentIndex = 0
			clearItem()
			nowPlaying.clear()
			queueInfo.queue.removeAll()
			queueInfo.nonShuffledQueue.removeAll()
		}
	}
	
	private func queueCount() -> Int {
		queueInfo.queue.count
	}
	
	private func currentPlaybackSeconds() -> Double {
		#if canImport(AppKit)
		if isUsingSonosEngine {
			return sonosPositionSeconds
		}
		if isUsingExclusiveEngine {
			return exclusiveEngine.currentTimeSeconds
		}
		#endif
		let seconds = avPlayer.currentTime().seconds
		return seconds.isNaN ? 0 : seconds
	}
	
	private func currentDurationSeconds() -> Double? {
		#if canImport(AppKit)
		if isUsingSonosEngine {
			return sonosDurationSeconds > 0 ? sonosDurationSeconds : nil
		}
		if isUsingExclusiveEngine {
			let duration = exclusiveEngine.durationSeconds
			return duration > 0 ? duration : nil
		}
		#endif
		guard let duration = avPlayer.currentItem?.duration.seconds, !duration.isNaN, duration > 0 else {
			return nil
		}
		return duration
	}
	
	private func fraction() -> Double {
		guard let totalTime = currentDurationSeconds() else {
			return 0
		}
		
		let r = currentPlaybackSeconds() / totalTime
//		print("fraction(): r: \(r), currentTime: \(currentPlaybackSeconds()), totalTime: \(totalTime)")
		
		return r
	}
	
	private func playbackTimeInfo() -> String {
		guard let totalTime = currentDurationSeconds() else {
			return ""
		}
		
		let currentTimeString = secondsToHoursMinutesSecondsString(seconds: Int(currentPlaybackSeconds()))
		let totalTimeString = secondsToHoursMinutesSecondsString(seconds: Int(totalTime))
		return "\(currentTimeString) / \(totalTimeString)"
	}
	
	/// The user set the volume: 0 mutes, anything above unmutes, and the level is never changed by muting
	private func volumeChanged(to volume: Float) {
		if volume == 0 {
			if !playbackInfo.isMuted {
				playbackInfo.isMuted = true
				return
			}
		} else if playbackInfo.isMuted {
			playbackInfo.isMuted = false
			return
		}
		applyVolume(unmutingDevice: true)
	}
	
	/// Puts the volume and mute where they play: AVPlayer, or in Direct Mode the device itself.
	/// - Parameter unmutingDevice: In Direct Mode, an audible volume also clears the device's mute, as the keyboard's
	///   volume keys do. Only for the user's own changes, not when the volume follows the device.
	private func applyVolume(unmutingDevice: Bool) {
		let volume = playbackInfo.volume
		let isMuted = playbackInfo.isMuted
		#if canImport(AppKit)
		if sonosManager.activeGroup != nil {
			sonosManager.setGroupVolume(volume, isMuted: isMuted)
			return
		}
		#endif
		avPlayer.isMuted = isMuted
		if audioDeviceManager.usesBitPerfectVolume {
			// Any software gain below 1.0 rewrites every sample, so leave AVPlayer at unity
			// and control loudness on the device itself (no-op on fixed-volume devices).
			avPlayer.volume = 1.0
			if isMuted {
				// The device's own mute keeps its volume. Only a device without one goes to volume 0, which the slider keeps apart.
				if audioDeviceManager.setHardwareMute(true) {
					hasMutedDevice = true
				} else if audioDeviceManager.setHardwareVolume(0) {
					lastHardwareVolumeWrite = .now
				}
				return
			}
			if audioDeviceManager.setHardwareVolume(volume) {
				lastHardwareVolumeWrite = .now
			}
			if hasMutedDevice {
				hasMutedDevice = false
				audioDeviceManager.setHardwareMute(false)
			} else if unmutingDevice && volume > 0 {
				// macOS can't unmute a device Tondal holds in exclusive (hog) mode, so the slider has to
				audioDeviceManager.unmuteHardware()
			}
		} else {
			avPlayer.volume = volume
		}
	}
	
	/// Re-applies the volume to the right place after Direct Mode or the output device changes.
	/// In Direct Mode the slider adopts the device's current hardware level so loudness doesn't jump, unless muted, when the device is silent on purpose.
	func syncVolumeRouting() {
		#if canImport(AppKit)
		// The slider is the Sonos group's volume, which a change of the local output must not touch
		if sonosManager.activeGroup != nil {
			return
		}
		#endif
		if audioDeviceManager.usesBitPerfectVolume, !playbackInfo.isMuted, let hardwareVolume = audioDeviceManager.hardwareVolume() {
			playbackInfo.adoptDeviceVolume(hardwareVolume)
		}
		applyVolume(unmutingDevice: false)
	}
	
	#if os(macOS)
	/// In Direct Mode the slider is the device's volume, which the system's volume keys or other apps can change too
	private func startPollingHardwareVolume() {
		hardwareVolumePollTask = Task { [weak self] in
			while !Task.isCancelled {
				try? await Task.sleep(for: .milliseconds(500))
				self?.adoptHardwareVolume()
			}
		}
	}
	
	private func adoptHardwareVolume() {
		// Muted, the device is silent on purpose, which isn't the volume
		guard sonosManager.activeGroup == nil, audioDeviceManager.usesBitPerfectVolume, !playbackInfo.isMuted else {
			return
		}
		// Don't move the slider back while it's being dragged
		if let lastHardwareVolumeWrite, ContinuousClock.now - lastHardwareVolumeWrite < .milliseconds(750) {
			return
		}
		guard let hardwareVolume = audioDeviceManager.hardwareVolume(),
			  abs(hardwareVolume - playbackInfo.volume) > 0.005 else {
			return
		}
		playbackInfo.adoptDeviceVolume(hardwareVolume)
	}
	
	// MARK: - Low-Level CoreAudio HAL Exclusive Engine Helpers
	
	private func startExclusivePlayback(
		track: MediaTrack,
		offlineURL: URL?,
		source: PlaybackSource?,
		streamFormat: StreamFormat,
		device: AudioOutputDevice,
		startAt seconds: Double,
		startPlaying: Bool,
		loadID: Int
	) async -> Bool {
		let fileURL: URL
		if let offlineURL {
			fileURL = offlineURL
		} else if let source, source.url.isFileURL {
			fileURL = source.url
		} else if let source {
			let qualityKey = (currentStreamQuality ?? currentAudioQuality).rawValue
			let cacheID = Self.exclusiveCacheID(for: track)
			if let cached = exclusiveTrackCache.existingURL(for: cacheID, qualityKey: qualityKey, pathExtension: source.pathExtension) {
				fileURL = cached
			} else {
				let destURL = exclusiveTrackCache.fileURL(for: cacheID, qualityKey: qualityKey, pathExtension: source.pathExtension)
				do {
					try await source.download(destURL)
					guard loadID == itemLoadID else { return false }
					exclusiveTrackCache.markStored(destURL)
					fileURL = destURL
				} catch {
					logger.warning("Exclusive mode download failed for \(track.title), falling back to AVPlayer: \(error.localizedDescription, privacy: .public)")
					audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: error.localizedDescription)
					return false
				}
			}
		} else {
			return false
		}
		
		guard loadID == itemLoadID else { return false }
		
		// Tear down any active AVPlayer mixer stream in our PID before acquiring hog mode and non-mixable format
		NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
		avPlayer.pause()
		avPlayer.replaceCurrentItem(with: nil)
		itemStatusObservation = nil
		
		let shouldPlayNow = startPlaying && playbackInfo.playing
		
		do {
			let session = try await exclusiveEngine.load(
				fileURL: fileURL,
				deviceID: device.id,
				targetSampleRate: streamFormat.sampleRate,
				targetBitDepth: resolvedBitDepth(for: streamFormat),
				startAt: seconds,
				startPlaying: shouldPlayNow
			)
			guard loadID == itemLoadID else {
				exclusiveEngine.stopAndRelease()
				return false
			}
			
			isUsingExclusiveEngine = true
			currentItemTrackID = track.id
			playbackInfo.seekable = session.durationSeconds > 0
			
			var updatedFormat = streamFormat
			if updatedFormat.sampleRate == nil {
				updatedFormat.sampleRate = session.sampleRate
			}
			// A lossy stream has no bit depth: the session's is the device's, not the track's
			currentStreamFormat = updatedFormat
			audioDeviceManager.updateExclusiveEngineState(
				hogActive: exclusiveEngine.isHogActive,
				integerMode: session.isIntegerMode,
				nonMixable: session.isNonMixable,
				formatDescription: session.formatDescription,
				error: nil
			)
			
			isFetchingStream = false
			updateLoading()
			playbackInfo.fraction = CGFloat(fraction())
			playbackInfo.playbackTimeInfo = playbackTimeInfo()
			updateActiveLyricsLine()
			
			// Paused or played while the device was negotiated: follow what the engine does, then what the user wants now
			let enginePlaying = exclusiveEngine.isPlaying
			if enginePlaying {
				startExclusiveTimePolling()
				unmuteDeviceForExclusivePlayback()
			} else {
				stopExclusiveTimePolling()
			}
			
			nowPlaying.update(track: track, artworkURL: artworkURL(for: track))
			nowPlaying.update(playing: enginePlaying, elapsed: exclusiveEngine.currentTimeSeconds)
			prefetchNextTrackForExclusive()
			if playbackInfo.playing && !enginePlaying {
				play()
			}
			return true
		} catch ExclusiveAudioEngine.EngineError.superseded {
			// A newer load, pause or stop replaced this one and owns the engine state now
			return false
		} catch {
			guard loadID == itemLoadID else {
				// A newer track's load owns the engine now, so leave its state alone
				return false
			}
			// Only a file that can't be read is worth downloading again; a busy or refusing device isn't the file's fault. A provider's own local file stays.
			if offlineURL == nil, source?.url.isFileURL != true, Self.isUnreadableFileError(error) {
				try? FileManager.default.removeItem(at: fileURL)
			}
			logger.warning("CoreAudio HAL exclusive playback failed on \(device.name, privacy: .public), falling back to AVPlayer: \(error.localizedDescription, privacy: .public)")
			exclusiveEngine.stopAndRelease()
			isUsingExclusiveEngine = false
			audioDeviceManager.updateExclusiveEngineState(
				hogActive: false,
				integerMode: false,
				nonMixable: false,
				formatDescription: nil,
				error: error.localizedDescription
			)
			return false
		}
	}
	
	/// The exclusive cache's key: Tidal's track ID, else a hash of the item's ID that stays the same across launches
	private static func exclusiveCacheID(for track: MediaTrack) -> Int {
		if track.id.provider == .tidal, let id = Int(track.id.value) {
			return id
		}
		var hash: UInt64 = 5381
		for byte in track.id.description.utf8 {
			hash = hash &* 33 &+ UInt64(byte)
		}
		return -Int(hash >> 2)
	}
	
	private static func isUnreadableFileError(_ error: Error) -> Bool {
		guard let engineError = error as? ExclusiveAudioEngine.EngineError else { return false }
		switch engineError {
		case .fileOpenFailed, .fileDecodeFailed:
			return true
		default:
			return false
		}
	}
	
	/// Stops exclusive playback before the app quits: gives the device back its mixable format and releases hog mode.
	/// The app terminates without deallocating the player, so `deinit` would never get to do it.
	func prepareForTermination() {
		#if canImport(AppKit)
		exclusiveTransitionTask?.cancel()
		exclusivePrefetchTask?.cancel()
		stopExclusiveTimePolling()
		exclusiveEngine.stopAndRelease()
		exclusiveEngine.waitForPendingCleanup()
		#endif
	}
	
	private func handleAudioRouteOrModeChange() {
		avPlayer.audioOutputDeviceUniqueID = audioDeviceManager.resolvedOutputDeviceUID
		syncVolumeRouting()
		
		guard let track = currentLoadedTrack else {
			audioDeviceManager.prepareForPlayback(
				streamSampleRate: audioDeviceManager.activeStreamSampleRate,
				streamBitDepth: audioDeviceManager.activeStreamBitDepth,
				isPlaying: playbackInfo.playing
			)
			return
		}
		
		let wantsExclusive = audioDeviceManager.shouldUseExclusiveHAL && !currentIsDolbyAtmos
		if wantsExclusive && audioDeviceManager.activeDevice == nil {
			itemLoadID += 1
			failExclusivePlayback(error: "No exclusive audio output device available")
			return
		}
		if isFetchingStream && exclusiveTransitionTask == nil && !isUsingExclusiveEngine {
			let queuedTrackID = queueInfo.currentIndex < queueInfo.queue.count ? queueInfo.queue[queueInfo.currentIndex].id : nil
			if queuedTrackID != nil && track.id != queuedTrackID {
				return
			}
		}
		let deviceChanged = isUsingExclusiveEngine
			&& exclusiveEngine.activeSession?.deviceID != audioDeviceManager.activeDevice?.id
		
		if wantsExclusive && (!isUsingExclusiveEngine || deviceChanged) {
			guard let device = audioDeviceManager.activeDevice else { return }
			let resumeSeconds = currentPlaybackSeconds()
			itemLoadID += 1
			let transitionLoadID = itemLoadID
			
			avPlayer.pause()
			stopExclusiveTimePolling()
			exclusiveEngine.stopAndRelease()
			isUsingExclusiveEngine = false
			isFetchingStream = true
			updateLoading()
			
			exclusiveTransitionTask?.cancel()
			exclusiveTransitionTask = Task { [weak self] in
				guard let self, transitionLoadID == self.itemLoadID else { return }
				let started = await self.startExclusivePlayback(
					track: track,
					offlineURL: self.currentOfflineFileURL,
					source: self.currentPlaybackSource,
					streamFormat: self.currentStreamFormat,
					device: device,
					startAt: resumeSeconds,
					startPlaying: self.playbackInfo.playing,
					loadID: transitionLoadID
				)
				guard transitionLoadID == self.itemLoadID else { return }
				if !started {
					let errorMessage = self.audioDeviceManager.exclusiveModeError ?? "CoreAudio exclusive playback unavailable"
					self.failExclusivePlayback(error: errorMessage)
				}
			}
		} else if !wantsExclusive && isUsingExclusiveEngine {
			itemLoadID += 1
			let resumeSeconds = exclusiveEngine.currentTimeSeconds
			let wasPlaying = playbackInfo.playing
			fallbackFromExclusiveToAVPlayer(atSeconds: resumeSeconds, shouldPlay: wasPlaying, error: nil)
		} else if !isUsingExclusiveEngine {
			audioDeviceManager.prepareForPlayback(
				streamSampleRate: audioDeviceManager.activeStreamSampleRate,
				streamBitDepth: audioDeviceManager.activeStreamBitDepth,
				isPlaying: playbackInfo.playing
			)
		}
	}
	
	private func failExclusivePlayback(error: String) {
		exclusiveTransitionTask?.cancel()
		stopExclusiveTimePolling()
		exclusiveEngine.stopAndRelease()
		isUsingExclusiveEngine = false
		NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
		avPlayer.pause()
		avPlayer.replaceCurrentItem(with: nil)
		itemStatusObservation = nil
		isFetchingStream = false
		updateLoading()
		playbackInfo.playing = false
		audioDeviceManager.updateExclusiveEngineState(
			hogActive: false,
			integerMode: false,
			nonMixable: false,
			formatDescription: nil,
			error: error
		)
		nowPlaying.update(playing: false, elapsed: currentPlaybackSeconds())
	}
	
	private func fallbackFromExclusiveToAVPlayer(atSeconds seconds: Double, shouldPlay: Bool, error: String?) {
		exclusiveTransitionTask?.cancel()
		stopExclusiveTimePolling()
		exclusiveEngine.stopAndRelease()
		isUsingExclusiveEngine = false
		audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: error)
		
		guard let track = currentLoadedTrack else {
			isFetchingStream = false
			updateLoading()
			return
		}
		
		let assetOptions = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
		let asset: AVURLAsset
		if let offlineURL = currentOfflineFileURL {
			asset = AVURLAsset(url: offlineURL, options: assetOptions)
		} else if let source = currentPlaybackSource {
			asset = source.makeAsset(assetOptions)
		} else {
			isFetchingStream = false
			updateLoading()
			return
		}
		
		if currentStreamFormat.sampleRate != nil {
			prepareAudioDevice(for: currentStreamFormat)
		}
		
		NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
		let item = AVPlayerItem(asset: asset)
		NotificationCenter.default.addObserver(self, selector: #selector(self.playerDidFinishPlaying(sender:)), name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: item)
		avPlayer.replaceCurrentItem(with: item)
		Task { await TrackpadBass.shared.attach(to: item) }
		currentItemTrackID = track.id
		isFetchingStream = false
		updateLoading()
		observeReadiness(of: item)
		
		if seconds > 0.1 {
			avPlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
		}
		if shouldPlay {
			avPlayer.play()
			playbackInfo.playing = true
		} else {
			playbackInfo.playing = false
		}
		nowPlaying.update(playing: shouldPlay, elapsed: seconds)
	}
	
	/// macOS can't unmute a device Tondal holds in exclusive (hog) mode, so playing does, unless Tondal's own volume is down
	private func unmuteDeviceForExclusivePlayback() {
		if !playbackInfo.isMuted && playbackInfo.volume > 0 {
			audioDeviceManager.unmuteHardware()
		}
	}
	
	private func startExclusiveTimePolling() {
		stopExclusiveTimePolling()
		exclusiveTimePollTask = Task { [weak self] in
			while !Task.isCancelled {
				try? await Task.sleep(for: .milliseconds(100))
				guard let self, self.isUsingExclusiveEngine else { break }
				self.playbackInfo.fraction = CGFloat(self.fraction())
				self.playbackInfo.playbackTimeInfo = self.playbackTimeInfo()
				self.updateActiveLyricsLine()
			}
		}
	}
	
	private func stopExclusiveTimePolling() {
		exclusiveTimePollTask?.cancel()
		exclusiveTimePollTask = nil
	}
	
	/// Downloads the next track in the queue into `exclusiveTrackCache` so track transitions start without waiting on the network.
	private func prefetchNextTrackForExclusive() {
		exclusivePrefetchTask?.cancel()
		guard audioDeviceManager.shouldUseExclusiveHAL else { return }
		let nextIndex = queueInfo.currentIndex + 1
		guard nextIndex < queueInfo.queue.count else { return }
		let nextTrack = queueInfo.queue[nextIndex]
		guard nextTrack.isPlayable else { return }
		
		let targetQuality = nextAudioQuality
		exclusivePrefetchTask = Task { [weak self] in
			guard let self else { return }
			// Give the current track's playback a moment before using network bandwidth
			try? await Task.sleep(for: .seconds(1))
			guard !Task.isCancelled else { return }
			if await self.context?.offline?.stream(forTrack: nextTrack.id) != nil {
				return
			}
			// A provider's local file plays as it is
			guard let stream = await self.playbackSource(for: nextTrack, quality: targetQuality),
				  !stream.url.isFileURL, !stream.isSpatialAudio, !Task.isCancelled else {
				return
			}
			let qualityKey = (stream.deliveredQuality.map(AudioQuality.init) ?? targetQuality).rawValue
			let cacheID = Self.exclusiveCacheID(for: nextTrack)
			if self.exclusiveTrackCache.existingURL(for: cacheID, qualityKey: qualityKey, pathExtension: stream.pathExtension) != nil {
				return
			}
			let destURL = self.exclusiveTrackCache.fileURL(for: cacheID, qualityKey: qualityKey, pathExtension: stream.pathExtension)
			if (try? await stream.download(destURL)) != nil, !Task.isCancelled {
				self.exclusiveTrackCache.markStored(destURL)
				logger.debug("Prefetched next track for exclusive playback: \(nextTrack.title)")
			}
		}
	}

	/// Easter egg: feel the low end on the Force Touch trackpad
	func toggleTrackpadBass() {
		if !TrackpadBassSettings.shared.toggle() {
			NSSound.beep()
		}
		if let item = avPlayer.currentItem {
			Task { await TrackpadBass.shared.attach(to: item) }
		}
	}
	#endif

	func increaseVolume() {
		var newVolume = playbackInfo.volume + 0.02
		if newVolume > 1 {
			newVolume = 1
		}
		playbackInfo.volume = newVolume
	}
	
	func decreaseVolume() {
		var newVolume = playbackInfo.volume - 0.02
		if newVolume < 0 {
			newVolume = 0
		}
		playbackInfo.volume = newVolume
	}
	
	/// Muting leaves the volume as it is, so unmuting plays at that volume, never louder
	func toggleMute() {
		playbackInfo.isMuted.toggle()
	}
	
	func currentQualityString() -> String {
		guard !queueInfo.queue.isEmpty else {
			return ""
		}
		if currentIsDolbyAtmos {
			return "ATMOS"
		}
		// Other providers' quality badges would only be Tidal's names, so the format says more
		guard let track = queueInfo.currentItem, track.id.provider == .tidal else {
			return currentStreamFormat.codec ?? ""
		}
		if let currentStreamQuality {
			return qualityToString(quality: currentStreamQuality)
		}
		guard let quality = track.bestQuality.map(AudioQuality.init) else {
			return ""
		}
		
		var chosenQuality = currentAudioQuality
//		print("\(chosenQuality) \(quality)")
		
		// Without a Hi-Res stream, Tidal falls back to lossless
		if chosenQuality == .max {
			chosenQuality = .high
		}
		if chosenQuality == .high && (quality == .medium || quality == .low) {
			chosenQuality = .medium
		}
		if chosenQuality == .medium && quality == .low {
			chosenQuality = .low
		}
		
		return qualityToString(quality: chosenQuality)
	}
	
	func maxQualityString() -> String {
		guard !queueInfo.queue.isEmpty else {
			return ""
		}
		guard let track = queueInfo.currentItem, track.id.provider == .tidal else {
			return currentStreamFormat.codec ?? ""
		}
		// Tidal reports Atmos-only tracks as LOW, which says nothing about the Atmos stream
		guard !track.isSpatialAudioOnly else {
			return "ATMOS"
		}
		guard let quality = track.bestQuality else {
			return ""
		}
		
		let stereoQuality = quality == .hiResLossless ? "MAX" : qualityToString(quality: AudioQuality(quality))
		return stereoQuality + (track.hasSpatialAudio ? " · ATMOS" : "")
	}
	
	private func qualityToString(quality: AudioQuality) -> String {
		switch quality {
		case .low:
			return "LOW 96"
		case .medium:
			return "LOW 320"
		case .high:
			return "HIGH"
		case .max:
			return "MAX"
		}
	}

	#if canImport(AppKit)
	// MARK: - Sonos Playback Helpers

	private func adoptSonosVolume(_ volume: Float) {
		// At 0 the slider mutes without changing the rooms' volumes
		if playbackInfo.isMuted && playbackInfo.volume == 0 {
			return
		}
		if abs(volume - playbackInfo.volume) > 0.005 {
			playbackInfo.adoptDeviceVolume(volume)
		}
	}

	private func handleSonosSelectionChange(_ group: SonosGroupTarget?) {
		let resumePos = currentPlaybackSeconds()
		let shouldPlay = playbackInfo.playing

		if let group {
			// Tear down local playback engines and switch to Sonos
			NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
			avPlayer.pause()
			avPlayer.replaceCurrentItem(with: nil)
			exclusiveTransitionTask?.cancel()
			exclusivePrefetchTask?.cancel()
			stopExclusiveTimePolling()
			exclusiveEngine.stopAndRelease()
			isUsingExclusiveEngine = false
			audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: nil)

			// The slider takes on the group's volume once it's read, so switching never makes the speakers louder
			sonosManager.syncMute(playbackInfo.isMuted)

			if let track = currentLoadedTrack {
				let loadID = itemLoadID
				let offlineURL = currentOfflineFileURL
				let source = currentPlaybackSource
				Task { @MainActor [weak self] in
					await self?.startSonosPlayback(
						track: track,
						offlineURL: offlineURL,
						source: source,
						group: group,
						startAt: resumePos,
						startPlaying: shouldPlay,
						loadID: loadID
					)
				}
			}
		} else {
			// Switching back from Sonos to CoreAudio
			sonosPlaybackTask?.cancel()
			sonosPlaybackTask = nil
			stopSonosTimePolling()
			isUsingSonosEngine = false
			sonosManager.transportStatus = "Idle"
			syncVolumeRouting()
			if let track = currentLoadedTrack {
				avSetItem(from: track)
			}
		}
	}

	@MainActor
	private func startSonosPlayback(
		track: MediaTrack,
		offlineURL: URL?,
		source: PlaybackSource?,
		group: SonosGroupTarget,
		startAt seconds: Double,
		startPlaying: Bool,
		loadID: Int
	) async {
		isFetchingStream = true
		sonosManager.transportStatus = "Buffering…"
		updateLoading()

		let fileURL: URL
		let pathExtension: String
		if let offlineURL {
			fileURL = offlineURL
			pathExtension = offlineURL.pathExtension
		} else if let source, source.url.isFileURL {
			fileURL = source.url
			pathExtension = source.pathExtension
		} else if let source {
			let qualityKey = (currentStreamQuality ?? currentAudioQuality).rawValue
			let cacheID = Self.exclusiveCacheID(for: track)
			pathExtension = source.pathExtension
			if let cached = exclusiveTrackCache.existingURL(for: cacheID, qualityKey: qualityKey, pathExtension: source.pathExtension) {
				fileURL = cached
			} else {
				let destURL = exclusiveTrackCache.fileURL(for: cacheID, qualityKey: qualityKey, pathExtension: source.pathExtension)
				do {
					try await source.download(destURL)
					guard loadID == itemLoadID else { return }
					exclusiveTrackCache.markStored(destURL)
					fileURL = destURL
				} catch {
					logger.error("Sonos download failed for \(track.title): \(error.localizedDescription, privacy: .public)")
					sonosManager.transportStatus = "Error: \(error.localizedDescription)"
					isFetchingStream = false
					playbackInfo.playing = false
					updateLoading()
					return
				}
			}
		} else {
			sonosManager.transportStatus = "No playable source"
			isFetchingStream = false
			updateLoading()
			return
		}

		guard loadID == itemLoadID else { return }

		// Ensure local engines are quiet
		NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
		avPlayer.pause()
		avPlayer.replaceCurrentItem(with: nil)
		if exclusiveEngine.isHogActive {
			exclusiveEngine.stopAndRelease()
			audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: nil)
		}

		let artistNames = track.artists.map(\.name).joined(separator: ", ")
		let albumTitle = track.album?.title ?? ""
		let artworkURL = track.album?.artwork.flatMap { artwork -> URL? in
			switch artwork {
			case .url(let url): return url
			case .variants(let variants): return variants.last?.url
			case .providerToken: return nil
			}
		}

		let shouldPlayNow = startPlaying && playbackInfo.playing

		do {
			try await sonosEngine.loadAndPlay(
				fileURL: fileURL,
				pathExtension: pathExtension,
				title: track.title,
				artist: artistNames,
				album: albumTitle,
				artworkURL: artworkURL,
				on: group,
				startPlaying: shouldPlayNow
			)
			guard loadID == itemLoadID else { return }

			isUsingSonosEngine = true
			sonosHasObservedPlaying = shouldPlayNow
			sonosPositionSeconds = seconds
			sonosDurationSeconds = track.duration
			currentItemTrackID = track.id
			isFetchingStream = false
			playbackInfo.seekable = true
			sonosManager.transportStatus = shouldPlayNow ? "Playing" : "Paused"

			if seconds > 1 {
				try? await sonosEngine.seek(to: seconds, on: group)
			}

			playbackInfo.fraction = CGFloat(fraction())
			playbackInfo.playbackTimeInfo = playbackTimeInfo()
			updateActiveLyricsLine()
			updateLoading()
			nowPlaying.update(playing: shouldPlayNow, elapsed: seconds)

			if shouldPlayNow {
				startSonosTimePolling()
			}
		} catch {
			guard loadID == itemLoadID else { return }
			logger.error("Sonos load failed for \(track.title): \(error.localizedDescription, privacy: .public)")
			sonosManager.transportStatus = "Error: \(error.localizedDescription)"
			isFetchingStream = false
			playbackInfo.playing = false
			updateLoading()
		}
	}

	private func startSonosTimePolling() {
		stopSonosTimePolling()
		sonosPollTask = Task { [weak self] in
			while !Task.isCancelled {
				try? await Task.sleep(for: .seconds(1))
				guard !Task.isCancelled, let self else { break }
				let active: (Bool, SonosGroupTarget?) = await MainActor.run {
					(self.isUsingSonosEngine, self.sonosManager.activeGroup)
				}
				guard active.0, let group = active.1 else { break }
				guard let snapshot = try? await self.sonosEngine.positionSnapshot(on: group) else { continue }
				await MainActor.run {
					guard self.isUsingSonosEngine else { return }
					if snapshot.duration > 0 {
						self.sonosDurationSeconds = snapshot.duration
					}
					if snapshot.transportState == "PLAYING" {
						self.sonosHasObservedPlaying = true
						self.sonosPositionSeconds = snapshot.relTime
						self.sonosManager.transportStatus = "Playing"
					} else if snapshot.transportState == "TRANSITIONING" {
						self.sonosManager.transportStatus = "Buffering…"
					} else if snapshot.transportState == "PAUSED_PLAYBACK" {
						self.sonosManager.transportStatus = "Paused"
					} else if snapshot.transportState == "STOPPED" && self.sonosHasObservedPlaying {
						self.sonosHasObservedPlaying = false
						self.sonosManager.transportStatus = "Idle"
						self.next()
						return
					}
					self.playbackInfo.fraction = CGFloat(self.fraction())
					self.playbackInfo.playbackTimeInfo = self.playbackTimeInfo()
					self.updateActiveLyricsLine()
				}
			}
		}
	}

	private func stopSonosTimePolling() {
		sonosPollTask?.cancel()
		sonosPollTask = nil
	}
	#endif
}
