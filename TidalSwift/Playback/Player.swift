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
	/// Plays the album, playlist or mix open in the window the user acts in. Returns false if there is none, or if it's the queue already.
	@ObservationIgnored var playOpenPage: () -> Bool = { false }
	/// Shows the track as playing in the window the user acts in
	@ObservationIgnored var openNowPlaying: (MediaTrack) -> Void = { _ in }
	/// Whether that page has the track
	@ObservationIgnored var isOnOpenPage: (MediaTrack) -> Bool = { _ in false }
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
	/// Plays instead of the local engines while a group is selected
	@ObservationIgnored private var activeSonosPlayer: SonosPlayer?
	/// Tells the current observation of the queue from outdated ones
	@ObservationIgnored private var sonosNeighborsID = 0
	@ObservationIgnored private var sonosNeighborsTask: Task<Void, Never>?
	@ObservationIgnored private var reconnectTask: Task<Void, Never>?
	/// The tracks around the current one, ready to play on a group
	@ObservationIgnored private var preparedSonosTracks: [MediaID: PreparedSonosTrack] = [:]
	@ObservationIgnored private lazy var sonosPlayer = SonosPlayer(manager: sonosManager, engine: sonosEngine, events: sonosEvents)
	@ObservationIgnored private lazy var sonosIdleWatcher = SonosIdleWatcher(engine: sonosEngine, player: sonosPlayer, events: sonosEvents)
	@ObservationIgnored private lazy var sonosEvents = SonosEvents(engine: sonosEngine)
	@ObservationIgnored private let sonosEngine = SonosPlaybackEngine()
	@ObservationIgnored private var currentOfflineFileURL: URL?
	@ObservationIgnored private var currentPlaybackSource: PlaybackSource?
	@ObservationIgnored private var currentLoadedTrack: MediaTrack?
	/// Whether the next track that plays on Sonos is shown, as the speaker's button started it
	@ObservationIgnored private var opensNextSonosTrack = false
	/// Whether the source is one that Sonos can play instead of the best one
	@ObservationIgnored private var isSourceLimitedForSonos = false
	/// Where the track goes on once it's loaded on another output, which has no position of its own until then
	@ObservationIgnored private var pendingResume: (trackID: MediaID, seconds: Double)?
	#endif
	public let playbackInfo = PlaybackInfo()
	public let queueInfo = QueueInfo()
	public let audioDeviceManager = AudioDeviceManager()
	public let sonosManager = SonosManager()
	@ObservationIgnored private let nowPlaying = NowPlaying()
	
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
			guard let self else { return }
			selectSonosPlayer(group == nil ? nil : sonosPlayer)
		}
		sonosIdleWatcher.idleGroups = { [weak self] in self?.idleSonosGroups() ?? [] }
		sonosIdleWatcher.isAppPlaying = { [weak self] in self?.playbackInfo.playing ?? false }
		sonosIdleWatcher.isPaused = { [weak self] in self?.sonosManager.buttonLearner.isLearning ?? false }
		sonosIdleWatcher.onPress = { [weak self] in self?.buttonWasPressed(on: $0, isPlaying: $1, isOwnTrack: $2) ?? false }
		sonosIdleWatcher.replacesOwnTrack = { [weak self] in self?.sonosManager.buttonPlaysOpenPage ?? false }
		sonosIdleWatcher.onOrphan = { [weak self] in self?.reconnect(to: $0) }
		sonosIdleWatcher.onReadyGroupsChange = { [weak self] in self?.sonosManager.readyGroupIDs = $0 }
		sonosEvents.onChange = { [weak self] groupID in
			self?.sonosIdleWatcher.groupChanged(groupID)
			self?.activeSonosPlayer?.groupChanged(groupID)
		}
		sonosManager.onIdleWatchChange = { [weak self] in self?.updateSonosIdleWatcher() }
		updateSonosIdleWatcher()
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
		
		nowPlaying.onCommand = { [weak self] in self?.perform($0, from: .system) }
	}
	
	private func perform(_ command: ExternalCommand, from controller: ExternalController) {
		#if canImport(AppKit)
		// Without an item, the speakers play something that isn't the app's to control
		if controller == .sonos {
			guard let activeSonosPlayer, activeSonosPlayer.hasItem else { return }
			// Selecting the group put the queue's track there, but nobody chose to play it
			if command == .play, !activeSonosPlayer.wasPlayed, sonosManager.answersButtons, playOpenPage() {
				opensNextSonosTrack = true
				if let group = sonosManager.activeGroup {
					activeSonosPlayer.silence(group)
				}
				activeSonosPlayer.unload()
				return
			}
		}
		#endif
		switch command {
		case .play: play()
		case .pause: pause()
		case .togglePlay: togglePlay()
		case .next: next()
		case .previous: previous()
		case .seek(let seconds): seek(toSeconds: seconds)
		}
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
			if let activeSonosPlayer {
				let track = queueInfo.queue[queueInfo.currentIndex]
				playbackInfo.playing = true
				queueInfo.addToHistory(track: track)
				if activeSonosPlayer.isLoaded {
					activeSonosPlayer.play()
					nowPlaying.update(playing: true, elapsed: activeSonosPlayer.position)
				} else if currentLoadedTrack?.id == track.id {
					loadCurrentTrackOnSonos(startAt: activeSonosPlayer.position)
				} else {
					avSetItem(from: track)
				}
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
		if let activeSonosPlayer {
			activeSonosPlayer.pause()
			playbackInfo.playing = false
			nowPlaying.update(playing: false, elapsed: activeSonosPlayer.position)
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
		if let activeSonosPlayer {
			activeSonosPlayer.seek(to: seconds)
			updateSonosProgress()
			nowPlaying.update(playing: playbackInfo.playing, elapsed: seconds)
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
	
	private func avSetItem(from track: MediaTrack, startAt seconds: Double = 0) {
		#if canImport(AppKit)
		if followSonosSkip(to: track) {
			return
		}
		pendingResume = seconds > 0 ? (track.id, seconds) : nil
		#endif
		itemLoadID += 1
		let loadID = itemLoadID
		avPlayer.pause()
		#if canImport(AppKit)
		activeSonosPlayer?.unload()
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
		playbackInfo.fraction = track.duration > 0 ? CGFloat(min(seconds / Double(track.duration), 1)) : 0
		playbackInfo.playbackTimeInfo = "\(secondsToHoursMinutesSecondsString(seconds: Int(seconds))) / \(secondsToHoursMinutesSecondsString(seconds: Int(track.duration.rounded())))"
		updateLoading()
		Task {
			await avSetItemAsync(from: track, startAt: seconds, loadID: loadID)
		}
	}
	
	private func avSetItemAsync(from track: MediaTrack, startAt seconds: Double, loadID: Int) async {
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
		
		#if canImport(AppKit)
		if activeSonosPlayer != nil {
			if await !startSonosPlayback(track: track, startAt: seconds, loadID: loadID) {
				skip()
			}
			return
		}
		#endif
		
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
		isSourceLimitedForSonos = false
		
		// Selected while the source was resolved
		if activeSonosPlayer != nil {
			if await !startSonosPlayback(track: track, startAt: seconds, loadID: loadID) {
				skip()
			}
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
				startAt: seconds,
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
		if seconds > 0 {
			avPlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
				Task { @MainActor in
					guard let self, loadID == self.itemLoadID else { return }
					#if canImport(AppKit)
					self.pendingResume = nil
					#endif
					self.updateActiveLyricsLine()
				}
			}
		}
		
		nowPlaying.update(track: track, artworkURL: artworkURL(for: track))
		if playbackInfo.playing {
			play()
		}
		nowPlaying.update(playing: playbackInfo.playing, elapsed: seconds)
	}
	
	/// Resolves the track's stream through the service that owns it
	private func playbackSource(for track: MediaTrack, quality: AudioQuality? = nil, allowsSpatialAudio: Bool = true) async -> PlaybackSource? {
		guard let service = context?.streaming.service(owning: track.id) else { return nil }
		do {
			return try await service.playbackSource(
				for: track.id,
				quality: AudioQualityTier(quality ?? nextAudioQuality),
				preferSpatialAudio: allowsSpatialAudio && preferDolbyAtmos && service.supports(.spatialAudio)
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
		if activeSonosPlayer != nil {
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
		activeSonosPlayer?.unload()
		exclusiveTransitionTask?.cancel()
		exclusivePrefetchTask?.cancel()
		stopExclusiveTimePolling()
		exclusiveEngine.stopAndRelease()
		isUsingExclusiveEngine = false
		currentOfflineFileURL = nil
		currentPlaybackSource = nil
		currentLoadedTrack = nil
		pendingResume = nil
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
		if let pendingResume, pendingResume.trackID == currentLoadedTrack?.id {
			return pendingResume.seconds
		}
		if let activeSonosPlayer {
			return activeSonosPlayer.position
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
		if let activeSonosPlayer {
			return activeSonosPlayer.duration > 0 ? activeSonosPlayer.duration : nil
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
			pendingResume = nil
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
		if isSourceLimitedForSonos, activeSonosPlayer == nil {
			avSetItem(from: track, startAt: currentPlaybackSeconds())
			return
		}
		let deviceChanged = isUsingExclusiveEngine
			&& exclusiveEngine.activeSession?.deviceID != audioDeviceManager.activeDevice?.id
		
		if wantsExclusive && (!isUsingExclusiveEngine || deviceChanged) {
			guard let device = audioDeviceManager.activeDevice else { return }
			let resumeSeconds = currentPlaybackSeconds()
			itemLoadID += 1
			let transitionLoadID = itemLoadID
			pendingResume = (track.id, resumeSeconds)
			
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
		pendingResume = nil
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
	// MARK: - Sonos Playback
	
	private func adoptSonosVolume(_ volume: Float) {
		// At 0 the slider mutes without changing the rooms' volumes
		if playbackInfo.isMuted && playbackInfo.volume == 0 {
			return
		}
		if abs(volume - playbackInfo.volume) > 0.005 {
			playbackInfo.adoptDeviceVolume(volume)
		}
	}

	private func selectSonosPlayer(_ player: SonosPlayer?) {
		let resumePosition = currentPlaybackSeconds()
		if let activeSonosPlayer {
			activeSonosPlayer.deactivate()
			activeSonosPlayer.onEvent = nil
			activeSonosPlayer.onCommand = nil
			activeSonosPlayer.onButtonPress = nil
		}
		activeSonosPlayer = player
		// Prepared for what the previous group can play
		preparedSonosTracks = [:]
		if let player {
			player.onEvent = { [weak self] in self?.handleSonosEvent($0) }
			player.onCommand = { [weak self] in self?.perform($0, from: .sonos) }
			player.onButtonPress = { [weak self] in self?.playOpenPageOnSonos() }
			player.activate()
		}
		
		if player != nil {
			stopLocalPlayback()
			exclusiveTransitionTask?.cancel()
			exclusivePrefetchTask?.cancel()
			// The slider takes on the group's volume once it's read, so switching never makes the speakers louder
			sonosManager.syncMute(playbackInfo.isMuted)
		} else {
			syncVolumeRouting()
		}
		
		guard let track = currentLoadedTrack else { return }
		// A newer track that is still loading goes to the new output by itself
		if isFetchingStream, queueInfo.queue.indices.contains(queueInfo.currentIndex),
		   queueInfo.queue[queueInfo.currentIndex].id != track.id {
			return
		}
		if player != nil {
			loadCurrentTrackOnSonos(startAt: resumePosition)
		} else {
			avSetItem(from: track, startAt: resumePosition)
		}
	}
	
	private func updateSonosIdleWatcher() {
		if sonosManager.watchesIdleGroups {
			sonosIdleWatcher.start()
		} else {
			sonosIdleWatcher.stop()
		}
	}
	
	/// The groups whose play button starts the app's music there
	private func idleSonosGroups() -> [SonosGroupTarget] {
		sonosManager.groups.filter { group in
			group.id != sonosManager.selectedGroupID || activeSonosPlayer?.hasItem != true
		}
	}
	
	/// Returns false if there is nothing to play
	private func buttonWasPressed(on group: SonosGroupTarget, isPlaying: Bool, isOwnTrack: Bool) -> Bool {
		guard sonosManager.answersButtons else { return false }
		let playsAlready = if isPlaying || playbackInfo.playing {
			playbackInfo.playing || playOpenPage()
		} else {
			// Pausing what plays there only makes way for music, else the button could never just pause
			isOwnTrack && sonosManager.buttonPlaysOpenPage && playOpenPage()
		}
		guard isPlaying || playsAlready else { return false }
		guard playsAlready || !queueInfo.queue.isEmpty else { return false }
		sonosPlayer.silence(group)
		sonosManager.showPress()
		opensNextSonosTrack = true
		if group.id != sonosManager.selectedGroupID {
			// Moves the current track there, at its position
			sonosManager.select(group: group)
		}
		if !playsAlready {
			play()
		}
		return true
	}
	
	/// Picks up what the group still plays from before the app was quit, as it only has a part of it
	private func reconnect(to group: SonosGroupTarget) {
		guard reconnectTask == nil, sonosManager.selectedGroupID == nil, !playbackInfo.playing, !isFetchingStream,
			  let track = currentLoadedTrack, track.id == queueInfo.currentItem?.id else { return }
		reconnectTask = Task {
			defer { reconnectTask = nil }
			do {
				guard try await sonosEngine.currentTitle(on: group) == track.title else {
					// Asked again with the next check, but not all the time
					try await Task.sleep(for: .seconds(5))
					return
				}
				// Downloaded before the group is touched, which keeps playing meanwhile
				_ = try await prepareSonosTrack(track)
				let snapshot = try await sonosEngine.positionSnapshot(on: group)
				guard snapshot.transportState == "PLAYING", sonosEngine.isDead(snapshot.trackURI),
					  sonosManager.selectedGroupID == nil, !playbackInfo.playing, currentLoadedTrack?.id == track.id else { return }
				logger.info("Reconnecting to \(group.displayName), which still plays \(track.title)")
				pendingResume = (track.id, snapshot.relTime)
				playbackInfo.playing = true
				sonosManager.select(group: group)
			} catch {
				logger.error("Couldn't reconnect to \(group.displayName): \(error.localizedDescription, privacy: .public)")
				try? await Task.sleep(for: .seconds(5))
			}
		}
	}
	
	/// The button of the group that plays for the app acts like the open page's play button: it only pauses and resumes what's on that page
	private func playOpenPageOnSonos() {
		guard sonosManager.answersButtons, sonosManager.buttonPlaysOpenPage else { return }
		sonosManager.showPress()
		guard let group = sonosManager.activeGroup, let track = queueInfo.currentItem, !isOnOpenPage(track), playOpenPage() else { return }
		opensNextSonosTrack = true
		activeSonosPlayer?.silence(group)
	}
	
	/// The speakers' controls come in as external commands instead
	private func handleSonosEvent(_ event: SonosPlayerEvent) {
		guard let activeSonosPlayer else { return }
		switch event {
		case .progressed:
			updateSonosProgress()
		case .finished:
			if playbackInfo.repeatState == .single {
				play()
			} else {
				next()
			}
		case .leftItem:
			if !isFetchingStream {
				loadCurrentTrackOnSonos(startAt: 0)
			}
		case .takenOver, .failed:
			playbackInfo.playing = false
			if event == .takenOver {
				playbackInfo.seekable = false
			}
			updateSonosProgress()
			nowPlaying.update(playing: false, elapsed: activeSonosPlayer.position)
		}
	}
	
	/// Keeps the tracks around the current one up to date in the group's queue while the queue changes
	private func syncSonosNeighbors() {
		sonosNeighborsID += 1
		let id = sonosNeighborsID
		sonosNeighborsTask?.cancel()
		guard let activeSonosPlayer, activeSonosPlayer.isLoaded else { return }
		let (previous, next, quality) = withObservationTracking {
			let neighbors = sonosNeighbors()
			return (neighbors.previous, neighbors.next, nextAudioQuality)
		} onChange: { [weak self] in
			Task { @MainActor in
				guard let self, id == self.sonosNeighborsID else { return }
				self.syncSonosNeighbors()
			}
		}
		// The current one is the previous or next one after a skip
		let ids = Set([previous?.id, next?.id, currentLoadedTrack?.id].compactMap(\.self))
		preparedSonosTracks = preparedSonosTracks.filter { ids.contains($0.key) && $0.value.requestedQuality == quality }
		func sendPrepared() {
			activeSonosPlayer.setNeighbors(SonosNeighbors(
				previous: previous.flatMap { preparedSonosTracks[$0.id]?.item },
				next: next.flatMap { preparedSonosTracks[$0.id]?.item }
			))
		}
		sendPrepared()
		sonosNeighborsTask = Task {
			for track in [next, previous].compactMap(\.self) {
				guard preparedSonosTracks[track.id] == nil else { continue }
				var prepared: PreparedSonosTrack?
				do {
					prepared = try await prepareSonosTrack(track)
				} catch {
					logger.error("Couldn't prepare \(track.title) for Sonos: \(error.localizedDescription, privacy: .public)")
				}
				guard !Task.isCancelled, id == sonosNeighborsID else { return }
				preparedSonosTracks[track.id] = prepared
				sendPrepared()
			}
		}
	}
	
	/// The tracks that `previous()` and `next()` go to
	private func sonosNeighbors() -> (previous: MediaTrack?, next: MediaTrack?) {
		let queue = queueInfo.queue
		let index = queueInfo.currentIndex
		let next: MediaTrack? = switch playbackInfo.repeatState {
		case .single: queue.element(at: index)
		case .all: queue.element(at: index + 1) ?? queue.first
		case .off: queue.element(at: index + 1)
		}
		return (index > 0 ? queue.element(at: index - 1) : nil, next)
	}
	
	private func sonosMetadata(for track: MediaTrack) -> SonosTrackMetadata {
		SonosTrackMetadata(
			title: track.title,
			artist: track.artists.map(\.name).joined(separator: ", "),
			album: track.album?.title ?? "",
			artworkURL: artworkURL(for: track)
		)
	}
	
	private func updateSonosProgress() {
		playbackInfo.fraction = CGFloat(fraction())
		playbackInfo.playbackTimeInfo = playbackTimeInfo()
		updateActiveLyricsLine()
	}
	
	private func stopLocalPlayback() {
		NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
		avPlayer.pause()
		avPlayer.replaceCurrentItem(with: nil)
		itemStatusObservation = nil
		stopExclusiveTimePolling()
		exclusiveEngine.stopAndRelease()
		isUsingExclusiveEngine = false
		audioDeviceManager.updateExclusiveEngineState(hogActive: false, integerMode: false, formatDescription: nil, error: nil)
	}
	
	private func loadCurrentTrackOnSonos(startAt seconds: Double) {
		guard let track = currentLoadedTrack, !followSonosSkip(to: track) else { return }
		itemLoadID += 1
		let loadID = itemLoadID
		pendingResume = (track.id, seconds)
		isFetchingStream = true
		updateLoading()
		Task {
			_ = await startSonosPlayback(track: track, startAt: seconds, loadID: loadID)
		}
	}
	
	/// Returns false if there is no source for the track
	private func startSonosPlayback(track: MediaTrack, startAt seconds: Double, loadID: Int) async -> Bool {
		guard loadID == itemLoadID, let activeSonosPlayer else { return true }
		isFetchingStream = true
		activeSonosPlayer.status = "Buffering…"
		updateLoading()
		stopLocalPlayback()
		
		do {
			let prepared: PreparedSonosTrack
			if let current = try await currentTrackForSonos(track) {
				prepared = current
			} else {
				prepared = try await prepareSonosTrack(track)
			}
			guard loadID == itemLoadID else { return true }
			guard self.activeSonosPlayer != nil else {
				avSetItem(from: track, startAt: seconds)
				return true
			}
			failedItems = 0
			useSonosTrack(prepared, for: track)
			try await activeSonosPlayer.load(prepared.item, startAt: seconds)
			guard loadID == itemLoadID else { return true }
			
			preparedSonosTracks[track.id] = prepared
			showSonosTrack(track)
			// Not for the previous queue's, which can load before the open page's does
			if opensNextSonosTrack, playbackInfo.playing {
				opensNextSonosTrack = false
				openNowPlaying(track)
			}
			// Follows what the user wants now, which can have changed while loading
			if playbackInfo.playing {
				play()
			} else {
				nowPlaying.update(playing: false, elapsed: seconds)
			}
			syncSonosNeighbors()
		} catch {
			guard loadID == itemLoadID else { return true }
			logger.error("Sonos playback failed for \(track.title): \(error.localizedDescription, privacy: .public)")
			activeSonosPlayer.status = "Error: \(error.localizedDescription)"
			opensNextSonosTrack = error is NoSourceError && opensNextSonosTrack
			if error is NoSourceError {
				return false
			}
			isFetchingStream = false
			playbackInfo.playing = false
			updateLoading()
			nowPlaying.update(playing: false, elapsed: seconds)
		}
		return true
	}
	
	private func useSonosTrack(_ prepared: PreparedSonosTrack, for track: MediaTrack) {
		currentAudioQuality = prepared.requestedQuality
		currentStreamQuality = prepared.streamQuality
		currentIsDolbyAtmos = false
		currentStreamFormat = prepared.streamFormat
		currentOfflineFileURL = prepared.offlineURL
		currentPlaybackSource = prepared.source
		currentLoadedTrack = track
		isSourceLimitedForSonos = prepared.isLimited
	}
	
	private func showSonosTrack(_ track: MediaTrack) {
		pendingResume = nil
		currentItemTrackID = track.id
		isFetchingStream = false
		playbackInfo.seekable = true
		updateLoading()
		updateSonosProgress()
		nowPlaying.update(track: track, artworkURL: artworkURL(for: track))
	}
	
	/// The group went on to the track by itself, so it isn't loaded again. Returns false if the group isn't at it.
	private func followSonosSkip(to track: MediaTrack) -> Bool {
		guard let activeSonosPlayer, let prepared = preparedSonosTracks[track.id],
			  activeSonosPlayer.adoptSkip(to: track.id) else { return false }
		itemLoadID += 1
		failedItems = 0
		if lyricsTrackID != track.id {
			resetLyricsFollowing()
		}
		useSonosTrack(prepared, for: track)
		showSonosTrack(track)
		nowPlaying.update(playing: playbackInfo.playing, elapsed: activeSonosPlayer.position)
		if playbackInfo.playing {
			queueInfo.addToHistory(track: track)
		}
		syncSonosNeighbors()
		return true
	}
	
	private struct NoSourceError: Error {}
	
	private struct PreparedSonosTrack {
		let item: SonosItem
		let offlineURL: URL?
		let source: PlaybackSource?
		let requestedQuality: AudioQuality
		let streamQuality: AudioQuality?
		let streamFormat: StreamFormat
		/// Whether it's not the best source, which Sonos can't play
		let isLimited: Bool
	}
	
	/// The source the track played from on another output, if Sonos can play it as well, which saves resolving it again
	private func currentTrackForSonos(_ track: MediaTrack) async throws -> PreparedSonosTrack? {
		guard currentLoadedTrack?.id == track.id, currentStreamFormat.trackID == track.id, currentStreamFormat.sampleRate != nil,
			  !currentIsDolbyAtmos, currentAudioQuality == nextAudioQuality, canPlayOnSonos(currentStreamFormat),
			  currentOfflineFileURL != nil || currentPlaybackSource != nil else { return nil }
		let (offlineURL, source, format, streamQuality, quality, isLimited) =
			(currentOfflineFileURL, currentPlaybackSource, currentStreamFormat, currentStreamQuality, currentAudioQuality, isSourceLimitedForSonos)
		return PreparedSonosTrack(
			item: try await sonosItem(for: track, offlineURL: offlineURL, source: source, quality: streamQuality ?? quality),
			offlineURL: offlineURL,
			source: source,
			requestedQuality: quality,
			streamQuality: streamQuality,
			streamFormat: format,
			isLimited: isLimited
		)
	}
	
	/// Sonos plays stereo with up to 48 kHz
	private func canPlayOnSonos(_ format: StreamFormat) -> Bool {
		(format.sampleRate ?? 0) <= 48_000 && (format.bitDepth ?? 16) <= sonosManager.activeGroup?.maxBitDepth ?? 24
	}
	
	/// Downloads the track in the best quality that a group can play, so that it can have it in its queue
	private func prepareSonosTrack(_ track: MediaTrack) async throws -> PreparedSonosTrack {
		guard track.isPlayable else { throw NoSourceError() }
		let quality = nextAudioQuality
		var isLimited = false
		if let offlineStream = await context?.offline?.stream(forTrack: track.id) {
			let format = await Self.audioFormat(of: AVURLAsset(url: offlineStream.url))
			if !offlineStream.isDolbyAtmos, canPlayOnSonos(format) {
				return try await preparedSonosTrack(track, offlineURL: offlineStream.url, source: nil, requestedQuality: quality, isLimited: false)
			}
			isLimited = true
		}
		
		var source = await playbackSource(for: track, quality: quality, allowsSpatialAudio: false)
		if let best = source, !best.url.isFileURL, best.deliveredQuality ?? AudioQualityTier(quality) == .hiResLossless,
		   best.sampleRate == nil || !canPlayOnSonos(StreamFormat(sampleRate: best.sampleRate, bitDepth: best.bitDepth)) {
			source = await playbackSource(for: track, quality: .high, allowsSpatialAudio: false)
			isLimited = true
		}
		guard let source else { throw NoSourceError() }
		return try await preparedSonosTrack(track, offlineURL: nil, source: source, requestedQuality: quality, isLimited: isLimited || preferDolbyAtmos)
	}
	
	private func preparedSonosTrack(
		_ track: MediaTrack,
		offlineURL: URL?,
		source: PlaybackSource?,
		requestedQuality: AudioQuality,
		isLimited: Bool
	) async throws -> PreparedSonosTrack {
		try Task.checkCancellation()
		let streamQuality = source?.deliveredQuality.map { AudioQuality($0) }
		let item = try await sonosItem(for: track, offlineURL: offlineURL, source: source, quality: streamQuality ?? (isLimited ? .high : requestedQuality))
		var format = await Self.audioFormat(of: AVURLAsset(url: item.fileURL))
		format.trackID = track.id
		return PreparedSonosTrack(
			item: item,
			offlineURL: offlineURL,
			source: source,
			requestedQuality: requestedQuality,
			streamQuality: streamQuality,
			streamFormat: format,
			isLimited: isLimited
		)
	}
	
	private func sonosItem(for track: MediaTrack, offlineURL: URL?, source: PlaybackSource?, quality: AudioQuality) async throws -> SonosItem {
		let file = try await sonosFile(for: track, offlineURL: offlineURL, source: source, quality: quality)
		return SonosItem(
			trackID: track.id,
			fileURL: file.url,
			pathExtension: file.pathExtension,
			metadata: sonosMetadata(for: track),
			duration: track.duration
		)
	}
	
	/// A complete local file, which the group can seek in
	private func sonosFile(for track: MediaTrack, offlineURL: URL?, source: PlaybackSource?, quality: AudioQuality) async throws -> (url: URL, pathExtension: String) {
		if let offlineURL {
			return (offlineURL, offlineURL.pathExtension)
		}
		guard let source else {
			throw URLError(.fileDoesNotExist)
		}
		if source.url.isFileURL {
			return (source.url, source.pathExtension)
		}
		let qualityKey = quality.rawValue
		let cacheID = Self.exclusiveCacheID(for: track)
		if let cached = exclusiveTrackCache.existingURL(for: cacheID, qualityKey: qualityKey, pathExtension: source.pathExtension) {
			return (cached, source.pathExtension)
		}
		let url = exclusiveTrackCache.fileURL(for: cacheID, qualityKey: qualityKey, pathExtension: source.pathExtension)
		try await source.download(url)
		exclusiveTrackCache.markStored(url)
		return (url, source.pathExtension)
	}
	#endif
}
