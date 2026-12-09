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

@Observable
class Player {
	private let session: Session
	private let streaming: StreamingServiceRegistry
	private let offline: Offline
	private var autoplayAfterAddNow: Bool
	
	private let avPlayer = AVPlayer()
	public let playbackInfo = PlaybackInfo()
	public let queueInfo = QueueInfo()
	public let audioDeviceManager = AudioDeviceManager()
	@ObservationIgnored private let nowPlaying: NowPlaying
	
	@ObservationIgnored private var timeObserverToken: Any?
	@ObservationIgnored private var lyricsTimeObserverToken: Any?
	@ObservationIgnored private var lyricsLineTimes: [Double] = []
	/// The track whose lyrics are followed, and the view that asked for it
	@ObservationIgnored private var lyricsTrackID: Int?
	@ObservationIgnored private var lyricsOwner: UUID?
	/// The track the player item plays, which lags behind the queue while its stream loads
	@ObservationIgnored private var currentItemTrackID: Int?
	
	@ObservationIgnored private var previousValue: Float = 1.0
	@ObservationIgnored private var hardwareVolumePollTask: Task<Void, Never>?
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
	
	init(session: Session, streaming: StreamingServiceRegistry, offline: Offline, audioQuality: AudioQuality, preferDolbyAtmos: Bool = false, autoplayAfterAddNow: Bool = true) {
		self.session = session
		self.streaming = streaming
		self.offline = offline
		self.currentAudioQuality = audioQuality
		self.nextAudioQuality = audioQuality
		self.preferDolbyAtmos = preferDolbyAtmos
		self.autoplayAfterAddNow = autoplayAfterAddNow
		self.nowPlaying = NowPlaying(session: session)
		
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
		
		playbackInfo.onVolumeChange = { [weak self] in self?.setVolume(to: $0) }
		playbackInfo.onShuffleChange = { [weak self] in self?.shuffle(enabled: $0) }
		
		#if os(macOS)
		avPlayer.audioOutputDeviceUniqueID = audioDeviceManager.resolvedOutputDeviceUID
		audioDeviceManager.onDeviceSelectionChange = { [weak self] uid in
			guard let self else { return }
			self.avPlayer.audioOutputDeviceUniqueID = uid
			self.audioDeviceManager.prepareForPlayback(
				streamSampleRate: self.audioDeviceManager.activeStreamSampleRate,
				streamBitDepth: self.audioDeviceManager.activeStreamBitDepth,
				isPlaying: self.playbackInfo.playing
			)
			self.syncVolumeRouting()
		}
		audioDeviceManager.onDirectModeChange = { [weak self] _ in
			guard let self else { return }
			self.audioDeviceManager.prepareForPlayback(
				streamSampleRate: self.audioDeviceManager.activeStreamSampleRate,
				streamBitDepth: self.audioDeviceManager.activeStreamBitDepth,
				isPlaying: self.playbackInfo.playing
			)
			self.syncVolumeRouting()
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
	}
	
	/// Highlights the line of the current track's synced lyrics that is sung, while the lyrics are visible.
	/// `owner` identifies the view, so one that disappears after another took over doesn't stop it.
	func followLyrics(ofTrack trackID: Int, lineTimes: [Double], owner: UUID) {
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
			let seconds = avPlayer.currentTime().seconds + 0.05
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
	func play(video: Video) async -> Bool {
		logger.debug("Play Video: \(video.title)")
		guard let url = await offline.playbackUrl(for: video) else {
			logger.error("No URL to play video \(video.id)")
			return false
		}
		pause()
		let controller = VideoPlayerController(videoUrl: url, volume: playbackInfo.volume)
		controller.window?.title = "\(video.title) - \(video.artists.formArtistString())"
		controller.showWindow(nil)
		return true
	}
	#endif
	
	func previous() {
		if avPlayer.currentTime().seconds >= 3 || queueInfo.currentIndex == 0 {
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
		guard let currentItem = avPlayer.currentItem else {
			return
		}
		seek(toSeconds: percentage * currentItem.duration.seconds)
	}
	
	func seek(toSeconds seconds: Double) {
		// While a new track loads, the current item is still the previous one, or its duration is unknown
		guard playbackInfo.seekable else {
			return
		}
		// Without zero tolerance, the audio can land off the reported time, which offsets the synced lyrics
		avPlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
			Task { @MainActor in
				self?.updateActiveLyricsLine()
			}
		}
		nowPlaying.update(playing: playbackInfo.playing, elapsed: seconds)
	}
	
	private func avSetItem(from track: Track) {
		itemLoadID += 1
		let loadID = itemLoadID
		// The lyrics view follows the new track's lyrics itself once it has them. The same track again keeps its lyrics.
		if lyricsTrackID != track.id {
			resetLyricsFollowing()
		}
		isFetchingStream = true
		itemStatusObservation = nil
		playbackInfo.seekable = false
		updateLoading()
		Task {
			await avSetItemAsync(from: track, loadID: loadID)
		}
	}
	
	private func avSetItemAsync(from track: Track, loadID: Int) async {
//		print("avSetItem(): \(track.title)")
		guard loadID == itemLoadID else {
			return
		}
		avPlayer.pause()
		
		func skip() {
			// The previous item stays current if nothing else gets loaded
			isFetchingStream = false
			playbackInfo.seekable = avPlayer.currentItem?.status == .readyToPlay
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
		if let offlineStream = await offline.stream(for: track) {
			asset = AVURLAsset(url: offlineStream.url, options: assetOptions)
			isDolbyAtmos = offlineStream.isDolbyAtmos
			// A local file's header is read right away
			streamFormat = await Self.audioFormat(of: asset)
			logger.debug("Play \(track.title) from offline URL\(offlineStream.isDolbyAtmos ? " (Dolby Atmos)" : ""): \(offlineStream.url)")
		} else {
			if let stream = try? await streaming.tidal.playbackSource(for: track, quality: AudioQualityTier(nextAudioQuality), preferSpatialAudio: preferDolbyAtmos) {
				// DASH streams only play through the asset the library makes
				asset = stream.makeAsset(assetOptions)
				isDolbyAtmos = stream.isSpatialAudio
				streamQuality = stream.deliveredQuality.map { AudioQuality($0) }
				streamFormat = StreamFormat(
					sampleRate: stream.sampleRate,
					bitDepth: stream.bitDepth,
					codec: stream.isSpatialAudio ? "Dolby Atmos" : (stream.pathExtension == "flac" ? "FLAC" : "AAC")
				)
				logger.debug("Play \(track.title) from online URL\(stream.isSpatialAudio ? " (Dolby Atmos)" : ""): \(stream.url)")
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
		// Switch the device before the new item starts rendering, which avoids a glitch at the start of the track
		if streamFormat.sampleRate != nil {
			prepareAudioDevice(for: streamFormat)
		}
		
		NotificationCenter.default.removeObserver(self, name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: avPlayer.currentItem)
		
		let item = AVPlayerItem(asset: asset)
		NotificationCenter.default.addObserver(self, selector: #selector(self.playerDidFinishPlaying(sender:)), name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: item)
		avPlayer.replaceCurrentItem(with: item)
		currentItemTrackID = track.id
		// The time starts over, which the periodic observer only notices a second later
		if lyricsTrackID == track.id {
			updateLyricsTimeObserver()
		}
		isFetchingStream = false
		updateLoading()
		observeReadiness(of: item)
		
		nowPlaying.update(track: track)
		if playbackInfo.playing {
			play()
		} else {
			nowPlaying.update(playing: false, elapsed: 0)
		}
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
	
	/// Matches the output device to the item once it's ready, if its format wasn't known before
	private func syncAudioDeviceToItem(_ item: AVPlayerItem) async {
		var format = currentStreamFormat
		if format.sampleRate == nil {
			var detected = await Self.audioFormat(of: item.asset)
			if detected.sampleRate == nil {
				// HLS assets, like the ones DASH streams play through, have no tracks, but the player item's tracks do
				detected = await Self.audioFormat(of: item)
			}
			// Another item became current in the meantime
			guard let currentItem = avPlayer.currentItem, currentItem === item else {
				return
			}
			format.sampleRate = detected.sampleRate
			format.bitDepth = format.bitDepth ?? detected.bitDepth
			format.codec = format.codec ?? detected.codec
			currentStreamFormat = format
		}
		prepareAudioDevice(for: format)
	}
	
	private func prepareAudioDevice(for format: StreamFormat) {
		var bitDepth = format.bitDepth
		if bitDepth == nil {
			// Lossy streams decode to at least 16 bit, and Max is Hi-Res
			let quality = currentStreamQuality ?? currentAudioQuality
			bitDepth = quality == .max && !currentIsDolbyAtmos ? 24 : 16
		}
		audioDeviceManager.prepareForPlayback(
			streamSampleRate: format.sampleRate,
			streamBitDepth: bitDepth,
			isPlaying: playbackInfo.playing
		)
	}
	
	nonisolated struct StreamFormat: Equatable, Sendable {
		/// In Hz
		var sampleRate: Double?
		/// Nil for lossy formats, or if it isn't known
		var bitDepth: Int?
		/// Like FLAC or AAC
		var codec: String?
		/// The track the format belongs to
		var trackID: Int?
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
		let isBuffering = avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
			&& avPlayer.reasonForWaitingToPlay != .noItemToPlay
		let loading = isFetchingStream || isBuffering
		if loading != playbackInfo.loading {
			playbackInfo.loading = loading
		}
	}
	
	private func clearItem() {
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
	
	private func add(playlists: [Playlist], _ when: When) {
		playlists.forEach { playlist in
			add(playlist: playlist, when)
		}
	}
	
	func add(playlist: Playlist, _ when: When) {
		Task {
			// Videos are left out, as they open in a window of their own. The track list would have their "Audio from video" track instead.
			let apiTracks = await session.playlistItems(playlistId: playlist.uuid)?.compactMap(\.track)
			let offlineTracks = await offline.getTracks(for: playlist)
			if let tracks = apiTracks ?? offlineTracks {
				add(tracks: tracks, when)
			}
		}
	}
	
	private func add(albums: [Album], _ when: When) {
		albums.forEach { album in
			add(album: album, when)
		}
	}
	
	func add(album: Album, _ when: When) {
		Task {
			let apiTracks = await session.albumTracks(albumId: album.id)
			let offlineTracks = await offline.getTracks(for: album)
			if let tracks = apiTracks ?? offlineTracks {
				add(tracks: tracks, when)
			} else if when == .now {
				clearQueue()
			}
		}
	}
	
	func add(artist: Artist, _ when: When) {
		Task {
			if let tracks = await session.artistTopTracks(artistId: artist.id) {
				add(tracks: tracks, when)
			}
		}
	}
	
	func add(track: Track, _ when: When) {
		add(tracks: [track], when)
	}
	
	enum When {
		case now
		case next
		case last
	}
	
	func add(tracks: [Track], _ when: When, playAt index: Int = 0) {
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
	private func addNow(tracks: [Track], playAt index: Int) {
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
	
	private func addNext(tracks: [Track]) {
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
	
	private func addLast(tracks: [Track]) {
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
	
	private func fraction() -> Double {
		guard let totalTime = avPlayer.currentItem?.duration.seconds else {
			return 0
		}
		guard !totalTime.isNaN else {
			return 0
		}
		
		let r = avPlayer.currentTime().seconds / totalTime
//		print("fraction(): r: \(r), currentTime: \(avPlayer.currentTime().seconds), totalTime: \(totalTime)")
		
		return r
	}
	
	private func playbackTimeInfo() -> String {
		guard let totalTime = avPlayer.currentItem?.duration.seconds else {
			return ""
		}
		guard !totalTime.isNaN else {
			return ""
		}
		
		let currentTimeString = secondsToHoursMinutesSecondsString(seconds: Int(avPlayer.currentTime().seconds))
		let totalTimeString = secondsToHoursMinutesSecondsString(seconds: Int(totalTime))
		return "\(currentTimeString) / \(totalTimeString)"
	}
	
	private func setVolume(to volume: Float) {
		if audioDeviceManager.usesBitPerfectVolume {
			// Any software gain below 1.0 rewrites every sample, so leave AVPlayer at unity
			// and control loudness on the device itself (no-op on fixed-volume devices)
			avPlayer.volume = 1.0
			if audioDeviceManager.setHardwareVolume(volume) {
				lastHardwareVolumeWrite = .now
			}
		} else {
			avPlayer.volume = volume
		}
	}
	
	/// Re-applies the volume to the right place after Direct Mode or the output device changes.
	/// In Direct Mode the slider adopts the device's current hardware level so loudness doesn't jump.
	func syncVolumeRouting() {
		if audioDeviceManager.usesBitPerfectVolume, let hardwareVolume = audioDeviceManager.hardwareVolume() {
			if abs(playbackInfo.volume - hardwareVolume) > 0.001 {
				playbackInfo.volume = hardwareVolume
			} else {
				setVolume(to: hardwareVolume)
			}
		} else {
			setVolume(to: playbackInfo.volume)
		}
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
		guard audioDeviceManager.usesBitPerfectVolume else {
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
	#endif
	
	func increaseVolume() {
		var newVolume = playbackInfo.volume + 0.1
		if newVolume > 1 {
			newVolume = 1
		}
		playbackInfo.volume = newVolume
	}
	
	func decreaseVolume() {
		var newVolume = playbackInfo.volume - 0.1
		if newVolume < 0 {
			newVolume = 0
		}
		playbackInfo.volume = newVolume
	}
	
	func toggleMute() {
		if playbackInfo.volume == 0 {
			playbackInfo.volume = previousValue
		} else {
			previousValue = playbackInfo.volume
			playbackInfo.volume = 0
		}
	}
	
	func currentQualityString() -> String {
		guard !queueInfo.queue.isEmpty else {
			return ""
		}
		if currentIsDolbyAtmos {
			return "ATMOS"
		}
		if let currentStreamQuality {
			return qualityToString(quality: currentStreamQuality)
		}
		guard let quality = queueInfo.queue[queueInfo.currentIndex].audioQuality else {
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
		let track = queueInfo.queue[queueInfo.currentIndex]
		// Tidal reports Atmos-only tracks as LOW, which says nothing about the Atmos stream
		guard track.hasStereo else {
			return track.hasDolbyAtmos ? "ATMOS" : ""
		}
		guard let quality = track.audioQuality else {
			return ""
		}
		
		let stereoQuality = track.hasHiRes ? "MAX" : qualityToString(quality: quality)
		return stereoQuality + (track.hasDolbyAtmos ? " · ATMOS" : "")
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
}
