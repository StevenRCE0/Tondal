import Foundation
import OSLog

#if canImport(AppKit)
import CoreAudio
import AudioToolbox
import Synchronization

nonisolated private let logger = Logger(category: "ExclusiveAudioEngine")

/// Low-level CoreAudio HAL playback engine for true Exclusive (Hog) Mode and Integer Mode.
///
/// Bypasses `AVPlayer`, `AudioQueue`, and `coreaudiod`'s software mixer by:
/// 1. Acquiring `kAudioDevicePropertyHogMode` for this process PID.
/// 2. Selecting a hardware-matched physical stream format (preferring non-mixable Integer PCM).
/// 3. Decoding audio directly with `ExtAudioFile` into the HAL's exact PCM format (zero resampling/float conversion when matched).
/// 4. Feeding `AudioDeviceCreateIOProcID` from a lock-free SPSC ring buffer with zero allocations on the real-time audio thread.
final class ExclusiveAudioEngine {
	enum EngineError: Error, LocalizedError {
		case noOutputStreams
		case hogModeUnavailable(OSStatus)
		case exclusiveFormatUnavailable(OSStatus)
		case nonMixableFormatsWithheld
		case invalidStreamFormat
		case fileOpenFailed(OSStatus)
		case fileDecodeFailed(OSStatus)
		case unsupportedClientFormat(OSStatus)
		case ioProcCreationFailed(OSStatus)
		case deviceStartFailed(OSStatus)
		case playbackStalled
		/// A newer load, play, pause or stop replaced this start before it finished; it changed nothing that the newer one owns
		case superseded
		
		var errorDescription: String? {
			switch self {
			case .noOutputStreams:
				"Audio device has no output streams"
			case .hogModeUnavailable(let status):
				"Exclusive hog mode unavailable (OSStatus \(status))"
			case .exclusiveFormatUnavailable(let status):
				"Device refused non-mixable exclusive format (OSStatus \(status))"
			case .nonMixableFormatsWithheld:
				"Device did not offer its non-mixable formats while the system mixer was releasing it"
			case .invalidStreamFormat:
				"Could not read device stream format"
			case .fileOpenFailed(let status):
				"Could not open audio file (OSStatus \(status))"
			case .fileDecodeFailed(let status):
				"Could not decode audio file (OSStatus \(status))"
			case .unsupportedClientFormat(let status):
				"Could not match decoder format to device (OSStatus \(status))"
			case .ioProcCreationFailed(let status):
				"Could not register CoreAudio HAL IOProc (OSStatus \(status))"
			case .deviceStartFailed(let status):
				"Could not start CoreAudio device (OSStatus \(status))"
			case .playbackStalled:
				"CoreAudio exclusive playback produced no output"
			case .superseded:
				"Exclusive playback start was replaced by a newer request"
			}
		}
	}
	
	struct SessionInfo: Equatable, Sendable {
		let deviceID: AudioDeviceID
		let sampleRate: Double
		let bitDepth: Int
		let isIntegerMode: Bool
		let isNonMixable: Bool
		let formatDescription: String
		let durationSeconds: Double
	}
	
	var onTrackFinished: (() -> Void)?
	var onDeviceDisconnected: (() -> Void)?
	var onPlaybackFailed: ((Error) -> Void)?
	/// Called when `isOpening` may have changed
	var onOpeningChanged: (() -> Void)?
	
	private(set) var isLoaded: Bool = false
	private(set) var isPlaying: Bool = false
	private(set) var isHogActive: Bool = false
	private(set) var activeSession: SessionInfo?
	
	private var currentFileURL: URL?
	private var currentDeviceID: AudioDeviceID?
	private var currentTargetSampleRate: Double?
	private var currentTargetBitDepth: Int?
	/// The device's mixable format from before it was switched to a non-mixable one, to give back to the system mixer.
	/// Also kept in UserDefaults while set, so a crash or a kill from Xcode doesn't leave the device non-mixable.
	private var savedMixableFormat: (streamID: AudioStreamID, format: AudioStreamBasicDescription)? {
		didSet {
			Self.persistPendingRestore(savedMixableFormat, deviceID: currentDeviceID)
		}
	}
	
	/// Bumped by every load, play, pause and stop. `startHAL` suspends while it negotiates the device, and a start
	/// whose generation is no longer current gives up instead of registering a second IOProc over the newer state.
	private var operationGeneration = 0
	private var startsInFlight = 0 {
		didSet { onOpeningChanged?() }
	}
	/// While a load reads its file off the main actor: whether it starts playing once read, as pause and play since asked
	private var pendingStartPlaying: Bool? {
		didSet { onOpeningChanged?() }
	}
	
	private var halContext: HALRenderContext?
	private var ioProcID: AudioDeviceIOProcID?
	private var decoder: FileDecoder?
	private var aliveListenerBlock: AudioObjectPropertyListenerBlock?
	private var aliveListenerDeviceID: AudioDeviceID?
	private var monitorTask: Task<Void, Never>?
	
	/// Saved playback position (in seconds) while paused and hog mode is released
	private var pausedPositionSeconds: Double = 0
	private var totalDurationSeconds: Double = 0
	
	var currentTimeSeconds: Double {
		if let halContext, isHogActive {
			return halContext.currentTimeSeconds
		}
		return pausedPositionSeconds
	}
	
	var durationSeconds: Double {
		totalDurationSeconds
	}
	
	/// A load or start is opening the file and the device, and takes no seek until it has
	var isOpening: Bool {
		pendingStartPlaying != nil || startsInFlight > 0
	}
	
	init() {
		Self.restorePendingMixableFormat()
	}
	
	@MainActor
	deinit {
		stopAndRelease()
	}
	
	/// Loads a local audio file and prepares exclusive HAL playback on `deviceID`.
	/// If `startPlaying` is true, acquires hog mode, locks the hardware physical format, and starts the HAL IOProc immediately.
	func load(
		fileURL: URL,
		deviceID: AudioDeviceID,
		targetSampleRate: Double?,
		targetBitDepth: Int?,
		startAt seconds: Double = 0,
		startPlaying: Bool
	) async throws -> SessionInfo {
		if startPlaying, isHogActive, currentDeviceID == deviceID {
			// Track change on the hogged device: keep hog mode and the exclusive format, so the system mixer
			// never gets the device back between tracks and the next track doesn't have to win it again
			stopKeepingDevice()
		} else {
			stopAndRelease()
		}
		let generation = operationGeneration
		pendingStartPlaying = startPlaying
		
		// Probe file metadata first so we know exact duration and native rate/depth before hogging hardware
		let probe: FileProbe
		do {
			probe = try await Self.probe(fileURL: fileURL)
		} catch {
			guard generation == operationGeneration else { throw EngineError.superseded }
			pendingStartPlaying = nil
			stopAndRelease()
			throw error
		}
		guard generation == operationGeneration else {
			throw EngineError.superseded
		}
		let shouldStart = pendingStartPlaying ?? startPlaying
		pendingStartPlaying = nil
		if !shouldStart, isHogActive {
			// Paused while the file was read: a paused engine gives the device back
			teardownHAL(restoreMixable: true)
		}
		currentFileURL = fileURL
		currentDeviceID = deviceID
		currentTargetSampleRate = targetSampleRate ?? probe.sampleRate
		currentTargetBitDepth = targetBitDepth ?? probe.bitDepth
		totalDurationSeconds = probe.durationSeconds
		pausedPositionSeconds = min(max(seconds, 0), probe.durationSeconds)
		isLoaded = true
		
		if shouldStart {
			do {
				return try await startHAL()
			} catch EngineError.superseded where isLoaded && !isPlaying && startsInFlight == 0 && currentFileURL == fileURL {
				// Paused while the device was being negotiated: the file stays loaded, paused at its position
				return pausedSession(probe: probe, deviceID: deviceID)
			}
		} else {
			return pausedSession(probe: probe, deviceID: deviceID)
		}
	}
	
	private func pausedSession(probe: FileProbe, deviceID: AudioDeviceID) -> SessionInfo {
		let sampleRate = currentTargetSampleRate ?? probe.sampleRate
		let bitDepth = currentTargetBitDepth ?? probe.bitDepth ?? 16
		let info = SessionInfo(
			deviceID: deviceID,
			sampleRate: sampleRate,
			bitDepth: bitDepth,
			isIntegerMode: false,
			isNonMixable: false,
			formatDescription: Self.formatSummary(sampleRate: sampleRate, bitDepth: bitDepth, isFloat: false, isNonMixable: false),
			durationSeconds: probe.durationSeconds
		)
		activeSession = info
		return info
	}
	
	/// Starts or resumes exclusive HAL playback from the current position.
	@discardableResult
	func play() async throws -> SessionInfo? {
		if pendingStartPlaying != nil {
			pendingStartPlaying = true
			throw EngineError.superseded
		}
		guard isLoaded else { return nil }
		if isPlaying, isHogActive, let activeSession {
			return activeSession
		}
		return try await startHAL()
	}
	
	/// Pauses playback, stops the HAL IOProc, and releases hog mode so other apps can use the audio device while paused.
	func pause() {
		if pendingStartPlaying != nil {
			pendingStartPlaying = false
			return
		}
		guard isLoaded else { return }
		operationGeneration &+= 1
		if let halContext {
			pausedPositionSeconds = halContext.currentTimeSeconds
		}
		isPlaying = false
		teardownHAL(restoreMixable: true)
	}
	
	/// Seeks to `seconds` with sample accuracy.
	func seek(toSeconds seconds: Double) {
		guard isLoaded, !isOpening else { return }
		let clamped = min(max(seconds, 0), totalDurationSeconds)
		pausedPositionSeconds = clamped
		guard let halContext, let decoder, isHogActive else {
			return
		}
		// Quiesce IOProc output (outputs silence) while resetting ring buffer and seeking decoder.
		// Sequentially consistent with the IOProc's `inCallback` store, so one of the two always sees the other.
		halContext.seeking.store(true, ordering: .sequentiallyConsistent)
		decoder.seek(toSeconds: clamped, halContext: halContext) { [weak halContext] in
			halContext?.seeking.store(false, ordering: .releasing)
		}
		// A finished track keeps its IOProc running silence until the next one loads. Seeking back into it (repeat one,
		// or the user scrubbing at the end) plays it again, so it needs the monitor for its end and stalls again too.
		if !isPlaying, let deviceID = currentDeviceID {
			isPlaying = true
			startMonitorTask(deviceID: deviceID)
		}
	}
	
	/// Stops the current track's output and clears the loaded file, but keeps hog mode and the exclusive format,
	/// so the next track on the same device starts without the system mixer taking the device back in between.
	/// The next `load` with `startPlaying` on that device reuses them; any other `load` or `stopAndRelease` releases them.
	func stopKeepingDevice() {
		operationGeneration &+= 1
		pendingStartPlaying = nil
		guard isHogActive else {
			stopAndRelease()
			return
		}
		isPlaying = false
		isLoaded = false
		teardownHAL(restoreMixable: false, releaseHog: false)
		currentFileURL = nil
		activeSession = nil
		pausedPositionSeconds = 0
		totalDurationSeconds = 0
	}
	
	/// Stops playback, tears down the HAL IOProc, releases hog mode, and clears the loaded file.
	func stopAndRelease() {
		operationGeneration &+= 1
		pendingStartPlaying = nil
		isPlaying = false
		isLoaded = false
		teardownHAL(restoreMixable: true)
		currentFileURL = nil
		currentDeviceID = nil
		currentTargetSampleRate = nil
		currentTargetBitDepth = nil
		activeSession = nil
		pausedPositionSeconds = 0
		totalDurationSeconds = 0
	}
	
	// MARK: - CoreAudio HAL Lifecycle
	
	/// Starts the HAL IOProc at `pausedPositionSeconds`. Seeks are refused until it has opened the file and the device.
	private func startHAL() async throws -> SessionInfo {
		guard let fileURL = currentFileURL, let deviceID = currentDeviceID else {
			throw EngineError.invalidStreamFormat
		}
		operationGeneration &+= 1
		let generation = operationGeneration
		startsInFlight += 1
		defer { startsInFlight -= 1 }
		
		teardownHAL(restoreMixable: false, releaseHog: false)
		
		// A cleanup queued by an earlier pause or stop may still hold or be about to release the device
		await Self.onHALQueue {}
		guard generation == operationGeneration else {
			throw EngineError.superseded
		}
		
		// 1. Acquire Exclusive Hog Mode for our PID (with brief retry while previous mixer stream tears down)
		do {
			try await Self.acquireHogMode(on: deviceID)
		} catch {
			guard generation == operationGeneration else {
				abandonSupersededStart(on: deviceID, previousMixableFormat: nil)
				throw EngineError.superseded
			}
			throw error
		}
		guard generation == operationGeneration else {
			abandonSupersededStart(on: deviceID, previousMixableFormat: nil)
			throw EngineError.superseded
		}
		isHogActive = true
		
		// 2. Configure physical stream format (preferring non-mixable Integer PCM when the device offers it)
		let configResult: FormatConfigResult
		do {
			configResult = try await Self.configureExclusiveFormat(
				on: deviceID,
				targetSampleRate: currentTargetSampleRate,
				targetBitDepth: currentTargetBitDepth
			)
		} catch {
			guard generation == operationGeneration else {
				abandonSupersededStart(on: deviceID, previousMixableFormat: nil)
				throw EngineError.superseded
			}
			teardownHAL(restoreMixable: true)
			throw error
		}
		guard generation == operationGeneration else {
			abandonSupersededStart(on: deviceID, previousMixableFormat: configResult.previousMixableFormat)
			throw EngineError.superseded
		}
		
		do {
			// Keep the mixable format saved by an earlier track while hog was held across the track change
			if let previousMixableFormat = configResult.previousMixableFormat {
				savedMixableFormat = previousMixableFormat
			}
			
			// 3–5. Read the settled HAL format, open the decoder for it and prefill the ring, off the main actor
			let prepared = try await Self.prepareDecoder(
				fileURL: fileURL,
				deviceID: deviceID,
				expectedFormat: configResult.expectedExclusiveFormat,
				startSeconds: pausedPositionSeconds
			)
			guard generation == operationGeneration else {
				abandonSupersededStart(on: deviceID, previousMixableFormat: nil)
				throw EngineError.superseded
			}
			let halFormat = prepared.halFormat
			let fileDecoder = prepared.decoder
			let context = prepared.context
			totalDurationSeconds = fileDecoder.durationSeconds
			
			// 6. Register raw CoreAudio HAL IOProc directly on the AudioDeviceID
			let created = await Self.createIOProc(on: deviceID, context: context)
			guard generation == operationGeneration else {
				if let procID = created.procID {
					Self.halQueue.async {
						AudioDeviceDestroyIOProcID(deviceID, procID)
						withExtendedLifetime(context) {}
					}
				}
				abandonSupersededStart(on: deviceID, previousMixableFormat: nil)
				throw EngineError.superseded
			}
			guard created.status == noErr, let procID = created.procID else {
				throw EngineError.ioProcCreationFailed(created.status)
			}
			
			self.decoder = fileDecoder
			self.halContext = context
			self.ioProcID = procID
			installAliveListener(on: deviceID)
			
			// 7. Start continuous background decoding and start the hardware audio clock
			context.playing.store(true, ordering: .releasing)
			fileDecoder.startDecodingLoop(into: context)
			
			// AudioDeviceStart answers EAGAIN while a USB device is still reconfiguring after a rate or format switch
			var startStatus = await Self.startDevice(deviceID, procID: procID)
			var startRetries = 0
			while true {
				guard generation == operationGeneration else {
					abandonSupersededStart(on: deviceID, previousMixableFormat: nil)
					throw EngineError.superseded
				}
				guard startStatus == OSStatus(EAGAIN), startRetries < 8 else { break }
				startRetries += 1
				try? await Task.sleep(for: .milliseconds(25 * startRetries))
				guard generation == operationGeneration else { continue }
				startStatus = await Self.startDevice(deviceID, procID: procID)
			}
			if startRetries > 0 {
				logger.debug("AudioDeviceStart on device \(deviceID) returned \(startStatus) after \(startRetries) busy retries")
			}
			guard startStatus == noErr else {
				throw EngineError.deviceStartFailed(startStatus)
			}
			guard Self.isHogModeOwnedBySelf(on: deviceID) else {
				throw EngineError.hogModeUnavailable(kAudioDevicePermissionsError)
			}
			
			isPlaying = true
			startMonitorTask(deviceID: deviceID)
			
			let isFloat = (halFormat.asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
			let isNonMixable = (halFormat.physicalFormat.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
			let isIntegerMode = !isFloat && isNonMixable
			let bits = Int(halFormat.physicalFormat.mBitsPerChannel > 0 ? halFormat.physicalFormat.mBitsPerChannel : halFormat.asbd.mBitsPerChannel)
			let summary = Self.formatSummary(
				sampleRate: halFormat.asbd.mSampleRate,
				bitDepth: bits,
				isFloat: isFloat,
				isNonMixable: isNonMixable
			)
			let session = SessionInfo(
				deviceID: deviceID,
				sampleRate: halFormat.asbd.mSampleRate,
				bitDepth: bits,
				isIntegerMode: isIntegerMode,
				isNonMixable: isNonMixable,
				formatDescription: summary,
				durationSeconds: fileDecoder.durationSeconds
			)
			activeSession = session
			logger.info("Started CoreAudio HAL exclusive playback on device \(deviceID): \(summary, privacy: .public) (integerMode=\(isIntegerMode))")
			return session
		} catch EngineError.superseded {
			throw EngineError.superseded
		} catch {
			teardownHAL(restoreMixable: true)
			throw error
		}
	}
	
	/// Cleans up after a start that a newer request replaced while it was suspended. The newer request owns the IOProc
	/// and the hog state now. If it still wants this device (a kept device or another start for it), only remember the
	/// original mixable format; otherwise give back the format and the hog this start took after the device was released.
	private func abandonSupersededStart(
		on deviceID: AudioDeviceID,
		previousMixableFormat: (streamID: AudioStreamID, format: AudioStreamBasicDescription)?
	) {
		let stillWanted = currentDeviceID == deviceID && (isHogActive || startsInFlight > 1)
		if stillWanted {
			if let previousMixableFormat, savedMixableFormat == nil {
				savedMixableFormat = previousMixableFormat
			}
			return
		}
		Self.halQueue.async {
			if let previousMixableFormat {
				Self.restorePhysicalFormat(previousMixableFormat.format, on: previousMixableFormat.streamID)
			}
			if Self.isHogModeOwnedBySelf(on: deviceID, maxAge: .zero) {
				Self.releaseHogMode(on: deviceID)
			}
			PropertyCache.shared.invalidateAll()
		}
	}
	
	private func teardownHAL(restoreMixable: Bool, releaseHog: Bool = true) {
		monitorTask?.cancel()
		monitorTask = nil
		removeAliveListener()
		
		// Mute IOProc first before stopping the hardware clock to prevent pops
		if let halContext {
			halContext.playing.store(false, ordering: .releasing)
		}
		
		let deviceID = currentDeviceID
		let stoppingProcID = ioProcID
		// The muted IOProc keeps reading its context until the queued stop, so the queue holds it until then
		let retiredContext = halContext
		ioProcID = nil
		
		decoder?.stop()
		decoder = nil
		halContext = nil
		
		let restoreFormat = restoreMixable ? savedMixableFormat : nil
		if restoreFormat != nil {
			savedMixableFormat = nil
		}
		let shouldReleaseHog = releaseHog && isHogActive
		if releaseHog {
			isHogActive = false
		}
		
		guard let deviceID, stoppingProcID != nil || restoreFormat != nil || shouldReleaseHog else { return }
		// Stopping, switching the format back and releasing hog wait on coreaudiod, so they run in order on the HAL queue
		Self.halQueue.async {
			if let stoppingProcID {
				AudioDeviceStop(deviceID, stoppingProcID)
				AudioDeviceDestroyIOProcID(deviceID, stoppingProcID)
			}
			withExtendedLifetime(retiredContext) {}
			if let restoreFormat {
				Self.restorePhysicalFormat(restoreFormat.format, on: restoreFormat.streamID)
			}
			if shouldReleaseHog {
				Self.releaseHogMode(on: deviceID)
			}
			PropertyCache.shared.invalidateAll()
		}
	}
	
	/// Blocks until queued device cleanup has reached coreaudiod, so quitting doesn't leave the device hogged or non-mixable.
	func waitForPendingCleanup() {
		Self.halQueue.sync {}
	}
	
	private func startMonitorTask(deviceID: AudioDeviceID) {
		monitorTask?.cancel()
		monitorTask = Task { [weak self] in
			var initialFrames: Int64?
			var stallTicks = 0
			while !Task.isCancelled {
				try? await Task.sleep(for: .milliseconds(100))
				guard let self, let context = self.halContext else { break }
				if let decodeError = self.decoder?.lastReadError.load(ordering: .acquiring), decodeError != noErr {
					logger.error("Exclusive HAL decode failed mid-track: \(decodeError)")
					self.isPlaying = false
					self.teardownHAL(restoreMixable: true)
					self.onPlaybackFailed?(EngineError.fileDecodeFailed(decodeError))
					break
				}
				if context.didFinish.load(ordering: .acquiring) {
					self.pausedPositionSeconds = self.totalDurationSeconds
					self.isPlaying = false
					self.onTrackFinished?()
					break
				}
				if self.isPlaying && !context.seeking.load(ordering: .acquiring) {
					if !Self.isHogModeOwnedBySelf(on: deviceID) {
						logger.warning("Lost exclusive hog ownership on device \(deviceID)")
						self.pausedPositionSeconds = context.currentTimeSeconds
						self.isPlaying = false
						self.teardownHAL(restoreMixable: true)
						self.onPlaybackFailed?(EngineError.hogModeUnavailable(kAudioDevicePermissionsError))
						break
					}
					let rendered = context.framesPlayed.load(ordering: .acquiring)
					let baseline = initialFrames ?? rendered
					if initialFrames == nil {
						initialFrames = rendered
					}
					if rendered == baseline && !context.isEOF.load(ordering: .acquiring) {
						stallTicks += 1
						if stallTicks >= 15 {
							logger.error("Exclusive HAL playback stalled with 0 rendered frames on device \(deviceID)")
							self.pausedPositionSeconds = context.currentTimeSeconds
							self.isPlaying = false
							self.teardownHAL(restoreMixable: true)
							self.onPlaybackFailed?(EngineError.playbackStalled)
							break
						}
					} else {
						stallTicks = 0
						initialFrames = rendered
					}
				} else {
					initialFrames = nil
					stallTicks = 0
				}
			}
		}
	}
	
	private func installAliveListener(on deviceID: AudioDeviceID) {
		removeAliveListener()
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyDeviceIsAlive,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
			Task { @MainActor in
				guard let self, self.aliveListenerDeviceID == deviceID else { return }
				if !Self.isDeviceAlive(deviceID) {
					logger.warning("Exclusive audio device \(deviceID) disconnected")
					self.pause()
					self.onDeviceDisconnected?()
				}
			}
		}
		aliveListenerBlock = block
		aliveListenerDeviceID = deviceID
		AudioObjectAddPropertyListenerBlock(deviceID, &address, DispatchQueue.main, block)
	}
	
	private func removeAliveListener() {
		if let block = aliveListenerBlock, let deviceID = aliveListenerDeviceID {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyDeviceIsAlive,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			AudioObjectRemovePropertyListenerBlock(deviceID, &address, DispatchQueue.main, block)
		}
		aliveListenerBlock = nil
		aliveListenerDeviceID = nil
	}
	
	// MARK: - CoreAudio HAL Property Helpers
	
	nonisolated private static func isDeviceAlive(_ deviceID: AudioDeviceID) -> Bool {
		cachedValue(UInt32.self, of: deviceID, kAudioDevicePropertyDeviceIsAlive, maxAge: steadyMaxAge).map { $0 != 0 } ?? false
	}
	
	nonisolated private static func isHogModeOwnedBySelf(on deviceID: AudioDeviceID, maxAge: Duration = steadyMaxAge) -> Bool {
		hogModeOwner(on: deviceID, maxAge: maxAge) == getpid()
	}
	
	/// The PID holding hog mode on the device, -1 when nobody does, or nil when it can't be read
	nonisolated private static func hogModeOwner(on deviceID: AudioDeviceID, maxAge: Duration = steadyMaxAge) -> pid_t? {
		cachedValue(pid_t.self, of: deviceID, kAudioDevicePropertyHogMode, maxAge: maxAge)
	}
	
	@concurrent
	nonisolated private static func acquireHogMode(on deviceID: AudioDeviceID) async throws {
		let myPID = getpid()
		if hogModeOwner(on: deviceID, maxAge: settleMaxAge) == myPID {
			return
		}
		
		var lastStatus: OSStatus = kAudioDevicePermissionsError
		for attempt in 0..<6 {
			let setStatus = await setHogOwner(myPID, on: deviceID)
			if setStatus == noErr {
				if hogModeOwner(on: deviceID, maxAge: settleMaxAge) == myPID {
					return
				}
				lastStatus = kAudioDevicePermissionsError
			} else {
				lastStatus = setStatus
			}
			if attempt < 5 {
				try? await Task.sleep(for: .milliseconds(30))
			}
		}
		throw EngineError.hogModeUnavailable(lastStatus)
	}
	
	nonisolated private static func releaseHogMode(on deviceID: AudioDeviceID) {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyHogMode,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var pid: pid_t = -1
		let size = UInt32(MemoryLayout<pid_t>.size)
		let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &pid)
		if status != noErr {
			logger.debug("Release hog mode on device \(deviceID) returned \(status)")
		}
	}
	
	nonisolated private static func restorePhysicalFormat(_ format: AudioStreamBasicDescription, on streamID: AudioStreamID) {
		var mutable = format
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioStreamPropertyPhysicalFormat,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
		let status = AudioObjectSetPropertyData(streamID, &address, 0, nil, size, &mutable)
		if status != noErr {
			logger.debug("Restore mixable physical format on stream \(streamID) returned \(status)")
		}
	}
	
	nonisolated private struct HALFormatResult {
		let asbd: AudioStreamBasicDescription
		let physicalFormat: AudioStreamBasicDescription
	}
	
	nonisolated private static func activeHALFormat(on deviceID: AudioDeviceID) -> HALFormatResult? {
		guard let streamID = outputStreamIDs(on: deviceID).first else { return nil }
		let virtualASBD = currentVirtualFormat(on: streamID)
			?? cachedValue(AudioStreamBasicDescription.self, of: deviceID, kAudioDevicePropertyStreamFormat, scope: kAudioDevicePropertyScopeOutput, maxAge: steadyMaxAge)
		guard let virtualASBD, virtualASBD.mSampleRate > 0, virtualASBD.mChannelsPerFrame > 0, virtualASBD.mBytesPerFrame > 0 else {
			return nil
		}
		let physicalASBD = currentPhysicalFormat(on: streamID) ?? virtualASBD
		return HALFormatResult(asbd: virtualASBD, physicalFormat: physicalASBD)
	}
	
	nonisolated private struct FormatConfigResult: Sendable {
		let previousMixableFormat: (streamID: AudioStreamID, format: AudioStreamBasicDescription)?
		let expectedExclusiveFormat: AudioStreamBasicDescription?
	}
	
	nonisolated private static func formatsMatch(_ lhs: AudioStreamBasicDescription, _ rhs: AudioStreamBasicDescription) -> Bool {
		let lFloat = (lhs.mFormatFlags & kAudioFormatFlagIsFloat) != 0
		let rFloat = (rhs.mFormatFlags & kAudioFormatFlagIsFloat) != 0
		let lNonMix = (lhs.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
		let rNonMix = (rhs.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
		return abs(lhs.mSampleRate - rhs.mSampleRate) < 1.0
			&& lhs.mFormatID == rhs.mFormatID
			&& lhs.mBitsPerChannel == rhs.mBitsPerChannel
			&& lFloat == rFloat
			&& lNonMix == rNonMix
	}
	
	/// Negotiates the hardware stream's physical format for exclusive playback, preferring non-mixable PCM when offered.
	@concurrent
	nonisolated private static func configureExclusiveFormat(
		on deviceID: AudioDeviceID,
		targetSampleRate: Double?,
		targetBitDepth: Int?
	) async throws -> FormatConfigResult {
		let streamIDs = outputStreamIDs(on: deviceID)
		guard let streamID = streamIDs.first else {
			throw EngineError.noOutputStreams
		}
		
		// coreaudiod stops the system mixer's IO on the device asynchronously after hog mode is taken, and a driver
		// with Integer Mode only lists its non-mixable formats once it has. Reading the list right away sees only the
		// mixable formats, so poll until the non-mixable ones show up or the mixer is gone and the list is final.
		let deviceUID = deviceUID(of: deviceID)
		let knownNonMixable = deviceUID.map { knownNonMixableDeviceUIDs.contains($0) } ?? false
		var physicalFormats: [AudioStreamRangedDescription] = []
		var pcmFormats: [AudioStreamRangedDescription] = []
		var nonMixableFormats: [AudioStreamRangedDescription] = []
		let maxPolls = knownNonMixable ? 80 : 24
		for attempt in 0..<maxPolls {
			// Read the mixer state before the list, so a list read after the mixer stopped is known to be final
			let mixerRunning = isDeviceRunningSomewhere(on: deviceID, maxAge: settleMaxAge)
			physicalFormats = availablePhysicalFormats(on: streamID, maxAge: settleMaxAge)
			pcmFormats = physicalFormats.filter { $0.mFormat.mFormatID == kAudioFormatLinearPCM }
			nonMixableFormats = pcmFormats.filter { ($0.mFormat.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0 }
			if !nonMixableFormats.isEmpty || (!mixerRunning && !knownNonMixable) {
				if attempt > 0 {
					logger.debug("Device \(deviceID) format list settled after \(attempt * 25) ms (nonMixable=\(!nonMixableFormats.isEmpty))")
				}
				break
			}
			try? await Task.sleep(for: .milliseconds(25))
		}
		
		if !nonMixableFormats.isEmpty, let deviceUID {
			rememberNonMixableDevice(uid: deviceUID)
		}
		// A device that has offered non-mixable formats before never gets a mixable stream instead
		if knownNonMixable && nonMixableFormats.isEmpty {
			logger.error("Device \(deviceID) withheld its non-mixable formats (mixer running: \(isDeviceRunningSomewhere(on: deviceID, maxAge: settleMaxAge))); refusing a mixable stream")
			throw EngineError.nonMixableFormatsWithheld
		}
		// Apple's built-in and most virtual drivers never offer non-mixable formats on current macOS. Hog mode alone
		// already keeps every other client off such a device, so a mixable format is the exclusive stream there.
		let candidateFormats = nonMixableFormats.isEmpty ? pcmFormats : nonMixableFormats
		guard !candidateFormats.isEmpty else {
			logger.warning("Device \(deviceID) advertises no physical Linear PCM formats")
			throw EngineError.exclusiveFormatUnavailable(kAudioFormatUnsupportedDataFormatError)
		}
		if nonMixableFormats.isEmpty {
			logger.info("Device \(deviceID) has never offered non-mixable formats; exclusive through hog mode alone")
		}
		
		let currentPhysical = currentPhysicalFormat(on: streamID, maxAge: settleMaxAge)
		var savedMixable: (AudioStreamID, AudioStreamBasicDescription)?
		
		// Pick the best supported rate among the candidate formats using exact/integer-multiple preference
		let availableRates = playableSampleRates(on: deviceID, formats: candidateFormats, bitDepth: targetBitDepth)
		let matchedRate = targetSampleRate.flatMap { rate in
			rate > 0 ? bestMatchingSampleRate(for: rate, supported: availableRates) : nil
		}
		
		guard var best = bestExclusivePhysicalFormat(from: candidateFormats, targetRate: matchedRate, targetBitDepth: targetBitDepth) else {
			throw EngineError.exclusiveFormatUnavailable(kAudioFormatUnsupportedDataFormatError)
		}
		if let matchedRate, matchedRate > 0, format(best, supportsRate: matchedRate, in: candidateFormats) {
			best.mSampleRate = matchedRate
		}
		let expectedExclusiveFormat = best
		let bestIsNonMixable = (best.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
		var expectedRate = best.mSampleRate
		var expectedFormat: AudioStreamBasicDescription?
		
		// Remember the mixable format so teardown can hand the device back to the system mixer in a usable state
		if bestIsNonMixable, let currentPhysical, (currentPhysical.mFormatFlags & kAudioFormatFlagIsNonMixable) == 0 {
			savedMixable = (streamID, currentPhysical)
		}
		
		let needsChange: Bool
		if let currentPhysical {
			needsChange = abs(currentPhysical.mSampleRate - best.mSampleRate) >= 1.0
				|| currentPhysical.mBitsPerChannel != best.mBitsPerChannel
				|| currentPhysical.mFormatFlags != best.mFormatFlags
				|| currentPhysical.mFormatID != best.mFormatID
		} else {
			needsChange = true
		}
		
		if needsChange {
			var lastStatus: OSStatus = noErr
			for attempt in 0..<6 {
				lastStatus = await setPhysicalFormat(best, on: streamID)
				if lastStatus == noErr {
					expectedFormat = best
					expectedRate = best.mSampleRate
					break
				}
				if attempt < 5 {
					try? await Task.sleep(for: .milliseconds(35))
				}
			}
			if expectedFormat == nil {
				savedMixable = nil
				logger.error("Failed to switch exclusive physical format on device \(deviceID) (nonMixable=\(bestIsNonMixable)): \(lastStatus)")
				throw EngineError.exclusiveFormatUnavailable(lastStatus)
			}
		} else {
			expectedFormat = best
		}
		
		// Wait for the DAC hardware clock, physical format, and HAL virtual format to settle before starting IOProc
		for _ in 0..<30 {
			let rateOK = expectedRate > 0 ? abs(nominalSampleRate(on: deviceID, maxAge: settleMaxAge) - expectedRate) < 1.0 : true
			let physicalOK: Bool
			if let expectedFormat, let current = currentPhysicalFormat(on: streamID, maxAge: settleMaxAge) {
				physicalOK = formatsMatch(current, expectedFormat)
			} else {
				physicalOK = false
			}
			// A mixable stream's virtual format stays float32 whatever the physical one is, so only its rate has to settle
			let virtualOK: Bool
			if let expectedFormat, let virtual = currentVirtualFormat(on: streamID, maxAge: settleMaxAge) {
				virtualOK = bestIsNonMixable
					? formatsMatch(virtual, expectedFormat)
					: abs(virtual.mSampleRate - expectedFormat.mSampleRate) < 1.0
			} else {
				virtualOK = false
			}
			if rateOK && physicalOK && virtualOK {
				break
			}
			try? await Task.sleep(for: .milliseconds(15))
		}
		
		// Give coreaudiod a brief window to tear down any active system mixer stream after hog + non-mixable switch
		for attempt in 0..<10 {
			if !isDeviceRunningSomewhere(on: deviceID, maxAge: settleMaxAge) {
				break
			}
			if attempt == 9 {
				logger.debug("Device \(deviceID) still reports runningSomewhere after hog/format switch; continuing")
			} else {
				try? await Task.sleep(for: .milliseconds(20))
			}
		}
		
		return FormatConfigResult(previousMixableFormat: savedMixable, expectedExclusiveFormat: expectedExclusiveFormat)
	}
	
	private static let pendingRestoreKey = "ExclusivePendingMixableRestore"
	
	private static func persistPendingRestore(
		_ saved: (streamID: AudioStreamID, format: AudioStreamBasicDescription)?,
		deviceID: AudioDeviceID?
	) {
		guard let saved else {
			UserDefaults.standard.removeObject(forKey: pendingRestoreKey)
			return
		}
		guard let deviceID, let uid = deviceUID(of: deviceID) else { return }
		var format = saved.format
		let data = Data(bytes: &format, count: MemoryLayout<AudioStreamBasicDescription>.size)
		UserDefaults.standard.set(["uid": uid, "format": data], forKey: pendingRestoreKey)
	}
	
	/// Gives a device back its mixable format if the previous run ended (crash, force quit, Xcode's Stop button) while it
	/// had the device switched to a non-mixable one. coreaudiod drops the hog with the process, but not the format, and
	/// a device left in a non-mixable format is silent for every other app.
	private static func restorePendingMixableFormat() {
		guard let entry = UserDefaults.standard.dictionary(forKey: pendingRestoreKey) else { return }
		UserDefaults.standard.removeObject(forKey: pendingRestoreKey)
		guard let uid = entry["uid"] as? String,
			  let data = entry["format"] as? Data,
			  data.count == MemoryLayout<AudioStreamBasicDescription>.size,
			  let deviceID = device(forUID: uid),
			  hogModeOwner(on: deviceID) == -1,
			  let streamID = outputStreamIDs(on: deviceID).first,
			  let current = currentPhysicalFormat(on: streamID),
			  (current.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0 else {
			return
		}
		let format = data.withUnsafeBytes { $0.loadUnaligned(as: AudioStreamBasicDescription.self) }
		logger.info("Restoring the mixable format of device \(deviceID), left non-mixable by the previous run")
		restorePhysicalFormat(format, on: streamID)
	}
	
	nonisolated private static func device(forUID uid: String) -> AudioDeviceID? {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let cfUID = uid as CFString
		var deviceID = AudioDeviceID(kAudioObjectUnknown)
		var size = UInt32(MemoryLayout<AudioDeviceID>.size)
		let status = withUnsafePointer(to: cfUID) { qualifier in
			AudioObjectGetPropertyData(
				AudioObjectID(kAudioObjectSystemObject),
				&address,
				UInt32(MemoryLayout<CFString>.size),
				qualifier,
				&size,
				&deviceID
			)
		}
		return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
	}
	
	nonisolated private static let nonMixableDeviceUIDsKey = "ExclusiveNonMixableDeviceUIDs"
	
	/// UIDs of devices that have listed non-mixable formats, which the engine then always requires for them
	nonisolated private static var knownNonMixableDeviceUIDs: Set<String> {
		Set(UserDefaults.standard.stringArray(forKey: nonMixableDeviceUIDsKey) ?? [])
	}
	
	nonisolated private static func rememberNonMixableDevice(uid: String) {
		var uids = knownNonMixableDeviceUIDs
		guard uids.insert(uid).inserted else { return }
		UserDefaults.standard.set(Array(uids), forKey: nonMixableDeviceUIDsKey)
	}
	
	nonisolated private static func deviceUID(of deviceID: AudioDeviceID) -> String? {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyDeviceUID,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var uid: Unmanaged<CFString>?
		var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
		guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid) == noErr, let uid else {
			return nil
		}
		return uid.takeRetainedValue() as String
	}
	
	/// Every HAL call that changes the device waits on coreaudiod, so they all run here in order, off the main actor.
	/// A start then always lands after the cleanup that an earlier pause or stop queued.
	nonisolated private static let halQueue = DispatchQueue(label: "ExclusiveAudioEngine.HAL", qos: .userInitiated)
	
	nonisolated private static func onHALQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
		await withCheckedContinuation { continuation in
			halQueue.async {
				let result = work()
				PropertyCache.shared.invalidateAll()
				continuation.resume(returning: result)
			}
		}
	}
	
	nonisolated private static func setHogOwner(_ pid: pid_t, on deviceID: AudioDeviceID) async -> OSStatus {
		await onHALQueue {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyHogMode,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			var owner = pid
			return AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(MemoryLayout<pid_t>.size), &owner)
		}
	}
	
	nonisolated private static func setPhysicalFormat(_ format: AudioStreamBasicDescription, on streamID: AudioStreamID) async -> OSStatus {
		await onHALQueue {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioStreamPropertyPhysicalFormat,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			var mutable = format
			return AudioObjectSetPropertyData(streamID, &address, 0, nil, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &mutable)
		}
	}
	
	nonisolated private static func startDevice(_ deviceID: AudioDeviceID, procID: AudioDeviceIOProcID) async -> OSStatus {
		await onHALQueue {
			AudioDeviceStart(deviceID, procID)
		}
	}
	
	nonisolated private static func isDeviceRunningSomewhere(on deviceID: AudioDeviceID, maxAge: Duration = steadyMaxAge) -> Bool {
		cachedValue(UInt32.self, of: deviceID, kAudioDevicePropertyDeviceIsRunningSomewhere, maxAge: maxAge).map { $0 != 0 } ?? false
	}
	
	/// Picks the optimal physical format when hog mode is held:
	/// 1. Matches target sample rate.
	/// 2. Strongly prefers **non-mixable Integer PCM** (true CoreAudio Integer Mode, bypassing float32 mixing).
	/// 3. Prefers the smallest bit depth >= targetBitDepth (e.g. 16-bit for 16-bit, 24-bit for 24-bit), else highest bit depth.
	nonisolated private static func bestExclusivePhysicalFormat(
		from formats: [AudioStreamRangedDescription],
		targetRate: Double?,
		targetBitDepth: Int?
	) -> AudioStreamBasicDescription? {
		let pcmFormats = formats.filter { $0.mFormat.mFormatID == kAudioFormatLinearPCM }
		guard !pcmFormats.isEmpty else { return nil }
		
		let ratePool: [AudioStreamRangedDescription]
		if let targetRate, targetRate > 0 {
			let matching = pcmFormats.filter { description($0, covers: targetRate) }
			ratePool = matching.isEmpty ? pcmFormats : matching
		} else {
			ratePool = pcmFormats
		}
		
		let desiredBits = targetBitDepth ?? 0
		let sorted = ratePool.sorted { lhs, rhs in
			let lInt = (lhs.mFormat.mFormatFlags & kAudioFormatFlagIsFloat) == 0
			let rInt = (rhs.mFormat.mFormatFlags & kAudioFormatFlagIsFloat) == 0
			let lNonMix = (lhs.mFormat.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
			let rNonMix = (rhs.mFormat.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
			let lBits = Int(lhs.mFormat.mBitsPerChannel)
			let rBits = Int(rhs.mFormat.mBitsPerChannel)
			
			// Prefer formats meeting the target bit depth first so we don't truncate 24-bit to 16-bit
			if desiredBits > 0 {
				let lMeets = lBits >= desiredBits
				let rMeets = rBits >= desiredBits
				if lMeets != rMeets { return lMeets }
			}
			
			// Prefer true Integer Mode (non-mixable integer PCM)
			let lTrueInteger = lInt && lNonMix
			let rTrueInteger = rInt && rNonMix
			if lTrueInteger != rTrueInteger { return lTrueInteger }
			
			// Next prefer integer over float
			if lInt != rInt { return lInt }
			
			// Next prefer non-mixable over mixable
			if lNonMix != rNonMix { return lNonMix }
			
			// Smallest bit depth that satisfies desiredBits, else largest available
			if desiredBits > 0, lBits >= desiredBits, rBits >= desiredBits {
				if lBits != rBits { return lBits < rBits }
			} else if lBits != rBits {
				return lBits > rBits
			}
			
			return lhs.mFormat.mChannelsPerFrame > rhs.mFormat.mChannelsPerFrame
		}
		return sorted.first?.mFormat
	}
	
	nonisolated private static func outputStreamIDs(on deviceID: AudioDeviceID) -> [AudioStreamID] {
		cachedArray(AudioStreamID.self, of: deviceID, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput, maxAge: steadyMaxAge)
	}
	
	nonisolated private static func availablePhysicalFormats(on streamID: AudioStreamID, maxAge: Duration = steadyMaxAge) -> [AudioStreamRangedDescription] {
		cachedArray(AudioStreamRangedDescription.self, of: streamID, kAudioStreamPropertyAvailablePhysicalFormats, maxAge: maxAge)
	}
	
	nonisolated private static func currentPhysicalFormat(on streamID: AudioStreamID, maxAge: Duration = steadyMaxAge) -> AudioStreamBasicDescription? {
		cachedValue(AudioStreamBasicDescription.self, of: streamID, kAudioStreamPropertyPhysicalFormat, maxAge: maxAge)
	}
	
	nonisolated private static func currentVirtualFormat(on streamID: AudioStreamID, maxAge: Duration = steadyMaxAge) -> AudioStreamBasicDescription? {
		cachedValue(AudioStreamBasicDescription.self, of: streamID, kAudioStreamPropertyVirtualFormat, maxAge: maxAge)
	}
	
	nonisolated private static func nominalSampleRate(on deviceID: AudioDeviceID, maxAge: Duration = steadyMaxAge) -> Double {
		cachedValue(Float64.self, of: deviceID, kAudioDevicePropertyNominalSampleRate, maxAge: maxAge) ?? 0
	}
	
	nonisolated private static func availableNominalSampleRates(on deviceID: AudioDeviceID) -> [Double] {
		let ranges = cachedArray(AudioValueRange.self, of: deviceID, kAudioDevicePropertyAvailableNominalSampleRates, maxAge: steadyMaxAge)
		guard !ranges.isEmpty else { return [] }
		let standardRates: [Double] = [44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000]
		var result = Set<Double>()
		for range in ranges {
			if abs(range.mMinimum - range.mMaximum) < 1.0 {
				result.insert(range.mMinimum)
			} else {
				for rate in standardRates where rate >= range.mMinimum && rate <= range.mMaximum {
					result.insert(rate)
				}
			}
		}
		return result.sorted()
	}
	
	nonisolated private static func playableSampleRates(on deviceID: AudioDeviceID, formats: [AudioStreamRangedDescription], bitDepth: Int?) -> [Double] {
		let nominal = availableNominalSampleRates(on: deviceID)
		let pcm = formats.filter { $0.mFormat.mFormatID == kAudioFormatLinearPCM }
		let pool = pcm.isEmpty ? formats : pcm
		let deepEnough = pool.filter { Int($0.mFormat.mBitsPerChannel) >= (bitDepth ?? 0) }
		let candidates = deepEnough.isEmpty ? pool : deepEnough
		guard !candidates.isEmpty else { return nominal }
		let playable = nominal.filter { rate in
			candidates.contains { description($0, covers: rate) }
		}
		return playable.isEmpty ? nominal : playable
	}
	
	nonisolated private static func bestMatchingSampleRate(for targetRate: Double, supported: [Double]) -> Double? {
		func isWhole(_ ratio: Double) -> Bool {
			abs(ratio.rounded() - ratio) < 0.001
		}
		let below = supported.filter { $0 < targetRate - 1.0 }
		let above = supported.filter { $0 > targetRate + 1.0 }
		return supported.first { abs($0 - targetRate) < 1.0 }
			?? below.filter { isWhole(targetRate / $0) }.max()
			?? above.filter { isWhole($0 / targetRate) }.min()
			?? below.max()
			?? above.min()
	}
	
	nonisolated private static func format(_ format: AudioStreamBasicDescription, supportsRate rate: Double, in formats: [AudioStreamRangedDescription]) -> Bool {
		formats.contains { desc in
			guard desc.mFormat.mFormatID == format.mFormatID,
				  desc.mFormat.mFormatFlags == format.mFormatFlags,
				  desc.mFormat.mBitsPerChannel == format.mBitsPerChannel,
				  desc.mFormat.mChannelsPerFrame == format.mChannelsPerFrame else {
				return false
			}
			return description(desc, covers: rate)
		}
	}
	
	nonisolated private static func description(_ desc: AudioStreamRangedDescription, covers rate: Double) -> Bool {
		let minRate = desc.mSampleRateRange.mMinimum
		let maxRate = desc.mSampleRateRange.mMaximum
		if minRate == 0 && maxRate == 0 {
			return abs(desc.mFormat.mSampleRate - rate) < 1.0
		}
		return rate >= minRate - 1.0 && rate <= maxRate + 1.0
	}
	
	nonisolated private static func formatSummary(sampleRate: Double, bitDepth: Int, isFloat: Bool, isNonMixable: Bool) -> String {
		let kHz = String(format: "%.1f kHz", sampleRate / 1000.0)
		let depthLabel = isFloat ? "\(bitDepth)-Bit Float" : (isNonMixable ? "\(bitDepth)-Bit Integer" : "\(bitDepth)-Bit")
		return "\(depthLabel) · \(kHz)"
	}
	
	nonisolated private struct FileProbe {
		let sampleRate: Double
		let bitDepth: Int?
		let durationSeconds: Double
	}
	
	nonisolated private static func probeFile(at url: URL) throws -> FileProbe {
		var extFile: ExtAudioFileRef?
		let openStatus = ExtAudioFileOpenURL(url as CFURL, &extFile)
		guard openStatus == noErr, let extFile else {
			throw EngineError.fileOpenFailed(openStatus)
		}
		defer { ExtAudioFileDispose(extFile) }
		
		var fileASBD = AudioStreamBasicDescription()
		var asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
		_ = ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileDataFormat, &asbdSize, &fileASBD)
		
		var frameLength: Int64 = 0
		var frameSize = UInt32(MemoryLayout<Int64>.size)
		_ = ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileLengthFrames, &frameSize, &frameLength)
		
		let sampleRate = fileASBD.mSampleRate > 0 ? fileASBD.mSampleRate : 44100
		let duration = frameLength > 0 ? Double(frameLength) / sampleRate : 0
		let bitDepth: Int?
		if fileASBD.mBitsPerChannel > 0 {
			bitDepth = Int(fileASBD.mBitsPerChannel)
		} else if fileASBD.mFormatID == kAudioFormatFLAC || fileASBD.mFormatID == kAudioFormatAppleLossless {
			switch fileASBD.mFormatFlags {
			case kAppleLosslessFormatFlag_16BitSourceData: bitDepth = 16
			case kAppleLosslessFormatFlag_20BitSourceData: bitDepth = 20
			case kAppleLosslessFormatFlag_24BitSourceData: bitDepth = 24
			case kAppleLosslessFormatFlag_32BitSourceData: bitDepth = 32
			default: bitDepth = nil
			}
		} else {
			bitDepth = nil
		}
		return FileProbe(sampleRate: sampleRate, bitDepth: bitDepth, durationSeconds: duration)
	}
	
	// MARK: - Off-Main Preparation
	
	nonisolated private struct PreparedDecoder: Sendable {
		let halFormat: HALFormatResult
		let decoder: FileDecoder
		let context: HALRenderContext
	}
	
	nonisolated private static let preparationQueue = DispatchQueue(label: "ExclusiveAudioEngine.Preparation", qos: .userInitiated)
	
	/// Runs file and decoder work that blocks, opening and decoding, off the main actor and the cooperative pool
	nonisolated private static func onPreparationQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
		try await withCheckedThrowingContinuation { continuation in
			preparationQueue.async {
				continuation.resume(with: Result { try work() })
			}
		}
	}
	
	nonisolated private static func prepareDecoder(
		fileURL: URL,
		deviceID: AudioDeviceID,
		expectedFormat: AudioStreamBasicDescription?,
		startSeconds: Double
	) async throws -> PreparedDecoder {
		try await onPreparationQueue {
			guard let halFormat = activeHALFormat(on: deviceID) else {
				throw EngineError.invalidStreamFormat
			}
			if let expectedFormat {
				let expectsNonMixable = (expectedFormat.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
				// A mixable stream's virtual format is always float32, so only compare its rate
				let virtualMatches = expectsNonMixable
					? formatsMatch(halFormat.asbd, expectedFormat)
					: abs(halFormat.asbd.mSampleRate - expectedFormat.mSampleRate) < 1.0
				let physicalMatches = formatsMatch(halFormat.physicalFormat, expectedFormat)
				if !virtualMatches || !physicalMatches {
					logger.warning("HAL stream format mismatch after switch (virtual flags=\(halFormat.asbd.mFormatFlags), physical flags=\(halFormat.physicalFormat.mFormatFlags), expected flags=\(expectedFormat.mFormatFlags))")
					throw EngineError.exclusiveFormatUnavailable(kAudioHardwareUnspecifiedError)
				}
			}
			
			// Decode straight into the HAL's exact PCM layout, through a 4 MiB lock-free ring
			let decoder = try FileDecoder(fileURL: fileURL, halFormat: halFormat)
			let context = HALRenderContext(
				ringCapacityBytes: 4 * 1024 * 1024,
				halSampleRate: halFormat.asbd.mSampleRate,
				clientChannels: decoder.clientChannels,
				bytesPerSample: decoder.bytesPerSample,
				ringBytesPerFrame: decoder.ringBytesPerFrame,
				halBytesPerFrame: Int(halFormat.asbd.mBytesPerFrame),
				halIsNonInterleaved: (halFormat.asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0,
				sampleFormat: halFormat.asbd
			)
			// Prefill before the HAL clock starts, so the first render cycle doesn't underrun
			let clampedStart = min(max(startSeconds, 0), decoder.durationSeconds)
			try decoder.prepareAndPrefill(atSeconds: clampedStart, into: context)
			return PreparedDecoder(halFormat: halFormat, decoder: decoder, context: context)
		}
	}
	
	nonisolated private static func createIOProc(
		on deviceID: AudioDeviceID,
		context: HALRenderContext
	) async -> (status: OSStatus, procID: AudioDeviceIOProcID?) {
		await onHALQueue {
			var procID: AudioDeviceIOProcID?
			let contextPointer = Unmanaged.passUnretained(context).toOpaque()
			let status = AudioDeviceCreateIOProcID(deviceID, exclusiveHALIOProc, contextPointer, &procID)
			return (status, procID)
		}
	}
	
	nonisolated private static func probe(fileURL: URL) async throws -> FileProbe {
		try await onPreparationQueue {
			try probeFile(at: fileURL)
		}
	}
	
	// MARK: - HAL Property Cache
	
	/// HAL property reads for the polls, kept until coreaudiod reports a change. A listener on each property read drops
	/// its entry, every change this engine makes drops them all, and an entry past its age is read again for a driver
	/// that never reports a change.
	nonisolated private final class PropertyCache: Sendable {
		struct Key: Hashable, Sendable {
			let object: AudioObjectID
			let selector: AudioObjectPropertySelector
			let scope: AudioObjectPropertyScope
		}
		
		private struct Entry {
			let bytes: [UInt8]
			let readAt: ContinuousClock.Instant
		}
		
		private struct State {
			var entries: [Key: Entry] = [:]
			var versions: [Key: Int] = [:]
			var listened: Set<Key> = []
			var epoch = 0
		}
		
		static let shared = PropertyCache()
		
		private let state = Mutex(State())
		private let listenerQueue = DispatchQueue(label: "ExclusiveAudioEngine.PropertyCache")
		
		private init() {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioHardwarePropertyDevices,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, listenerQueue) { [weak self] _, _ in
				self?.invalidateAll()
			}
		}
		
		/// The cached bytes of `key` when younger than `maxAge`, else `fetch`'s. A read that a change overtook isn't kept.
		func bytes(_ key: Key, maxAge: Duration, fetch: () -> [UInt8]?) -> [UInt8]? {
			let now = ContinuousClock.now
			let lookup = state.withLock { state -> (cached: [UInt8]?, needsListener: Bool, epoch: Int, version: Int) in
				let version = state.versions[key, default: 0]
				if let entry = state.entries[key], now - entry.readAt <= maxAge {
					return (entry.bytes, false, state.epoch, version)
				}
				return (nil, state.listened.insert(key).inserted, state.epoch, version)
			}
			if let cached = lookup.cached {
				return cached
			}
			// Listen before reading, so a change right after the read still drops it
			if lookup.needsListener {
				addListener(for: key)
			}
			guard let fresh = fetch() else { return nil }
			state.withLock { state in
				if state.epoch == lookup.epoch, state.versions[key, default: 0] == lookup.version {
					state.entries[key] = Entry(bytes: fresh, readAt: now)
				}
			}
			return fresh
		}
		
		func invalidate(_ key: Key) {
			state.withLock { state in
				state.entries[key] = nil
				state.versions[key, default: 0] += 1
			}
		}
		
		func invalidateAll() {
			state.withLock { state in
				state.entries.removeAll()
				state.epoch += 1
			}
		}
		
		private func addListener(for key: Key) {
			var address = AudioObjectPropertyAddress(
				mSelector: key.selector,
				mScope: key.scope,
				mElement: kAudioObjectPropertyElementMain
			)
			let status = AudioObjectAddPropertyListenerBlock(key.object, &address, listenerQueue) { [weak self] _, _ in
				self?.invalidate(key)
			}
			if status != noErr {
				_ = state.withLock { $0.listened.remove(key) }
			}
		}
	}
	
	/// How stale a cached read may be: the playback monitor's, and the negotiation's while it waits for the device to settle
	nonisolated private static let steadyMaxAge: Duration = .seconds(1)
	nonisolated private static let settleMaxAge: Duration = .milliseconds(100)
	
	nonisolated private static func cachedValue<T: BitwiseCopyable>(
		_ type: T.Type,
		of object: AudioObjectID,
		_ selector: AudioObjectPropertySelector,
		scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
		maxAge: Duration
	) -> T? {
		let key = PropertyCache.Key(object: object, selector: selector, scope: scope)
		let bytes = PropertyCache.shared.bytes(key, maxAge: maxAge) {
			var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
			var buffer = [UInt8](repeating: 0, count: MemoryLayout<T>.size)
			var size = UInt32(buffer.count)
			let status = buffer.withUnsafeMutableBytes { raw in
				AudioObjectGetPropertyData(object, &address, 0, nil, &size, raw.baseAddress!)
			}
			return status == noErr && Int(size) == MemoryLayout<T>.size ? buffer : nil
		}
		return bytes?.withUnsafeBytes { $0.loadUnaligned(as: T.self) }
	}
	
	nonisolated private static func cachedArray<T: BitwiseCopyable>(
		_ type: T.Type,
		of object: AudioObjectID,
		_ selector: AudioObjectPropertySelector,
		scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
		maxAge: Duration
	) -> [T] {
		let key = PropertyCache.Key(object: object, selector: selector, scope: scope)
		let bytes = PropertyCache.shared.bytes(key, maxAge: maxAge) {
			var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
			var size: UInt32 = 0
			guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return nil }
			guard size > 0 else { return [] }
			var buffer = [UInt8](repeating: 0, count: Int(size))
			let status = buffer.withUnsafeMutableBytes { raw in
				AudioObjectGetPropertyData(object, &address, 0, nil, &size, raw.baseAddress!)
			}
			return status == noErr ? Array(buffer.prefix(Int(size))) : nil
		}
		guard let bytes else { return [] }
		let stride = MemoryLayout<T>.stride
		return bytes.withUnsafeBytes { raw in
			(0..<(raw.count / stride)).map { raw.loadUnaligned(fromByteOffset: $0 * stride, as: T.self) }
		}
	}
	
	// MARK: - Lock-Free Real-Time Audio Context
	
	/// Shared between the background decoder thread (single producer) and CoreAudio HAL IOProc (single consumer).
	/// Zero heap allocations and zero locks occur inside the HAL IOProc.
	nonisolated fileprivate final class HALRenderContext: @unchecked Sendable {
		let storage: UnsafeMutableRawPointer
		let capacity: Int
		let mask: Int64
		let scratch: UnsafeMutableRawPointer
		let scratchCapacity: Int
		
		let halSampleRate: Double
		let clientChannels: Int
		let bytesPerSample: Int
		let ringBytesPerFrame: Int
		let halBytesPerFrame: Int
		let halIsNonInterleaved: Bool
		let bassLayout: BassSampleLayout?
		let bassFollower = BassFollower()
		
		let readPos = Atomic<Int64>(0)
		let writePos = Atomic<Int64>(0)
		let framesPlayed = Atomic<Int64>(0)
		let playing = Atomic<Bool>(false)
		let seeking = Atomic<Bool>(false)
		let inCallback = Atomic<Bool>(false)
		let isEOF = Atomic<Bool>(false)
		let didFinish = Atomic<Bool>(false)
		
		init(
			ringCapacityBytes: Int,
			halSampleRate: Double,
			clientChannels: Int,
			bytesPerSample: Int,
			ringBytesPerFrame: Int,
			halBytesPerFrame: Int,
			halIsNonInterleaved: Bool,
			sampleFormat: AudioStreamBasicDescription
		) {
			// Ensure power of two for bitmask indexing
			var cap = 1
			while cap < ringCapacityBytes {
				cap <<= 1
			}
			self.capacity = cap
			self.mask = Int64(cap - 1)
			self.storage = UnsafeMutableRawPointer.allocate(byteCount: cap, alignment: 64)
			self.storage.initializeMemory(as: UInt8.self, repeating: 0, count: cap)
			
			let scratchSize = max(65536, 8192 * max(ringBytesPerFrame, halBytesPerFrame))
			self.scratchCapacity = scratchSize
			self.scratch = UnsafeMutableRawPointer.allocate(byteCount: scratchSize, alignment: 64)
			
			self.halSampleRate = halSampleRate
			self.clientChannels = clientChannels
			self.bytesPerSample = bytesPerSample
			self.ringBytesPerFrame = ringBytesPerFrame
			self.halBytesPerFrame = halBytesPerFrame
			self.halIsNonInterleaved = halIsNonInterleaved
			self.bassLayout = BassSampleLayout(
				formatFlags: sampleFormat.mFormatFlags,
				bitsPerChannel: Int(sampleFormat.mBitsPerChannel),
				bytesPerSample: bytesPerSample,
				channels: clientChannels,
				frameStride: ringBytesPerFrame,
				sampleRate: halSampleRate
			)
		}
		
		deinit {
			storage.deallocate()
			scratch.deallocate()
		}
		
		var currentTimeSeconds: Double {
			guard halSampleRate > 0 else { return 0 }
			return Double(framesPlayed.load(ordering: .acquiring)) / halSampleRate
		}
		
		var availableToWrite: Int {
			let w = writePos.load(ordering: .relaxed)
			let r = readPos.load(ordering: .acquiring)
			return capacity - Int(w - r)
		}
		
		var availableToRead: Int {
			let w = writePos.load(ordering: .acquiring)
			let r = readPos.load(ordering: .relaxed)
			return Int(w - r)
		}
		
		/// Producer-only write into the lock-free ring buffer.
		@discardableResult
		func write(from source: UnsafeRawPointer, byteCount: Int) -> Int {
			guard byteCount > 0 else { return 0 }
			let w = writePos.load(ordering: .relaxed)
			let r = readPos.load(ordering: .acquiring)
			let free = capacity - Int(w - r)
			let toWrite = min(byteCount, free)
			guard toWrite > 0 else { return 0 }
			
			let offset = Int(w & mask)
			let first = min(toWrite, capacity - offset)
			memcpy(storage.advanced(by: offset), source, first)
			if toWrite > first {
				memcpy(storage, source.advanced(by: first), toWrite - first)
			}
			writePos.store(w + Int64(toWrite), ordering: .releasing)
			return toWrite
		}
		
		/// Consumer-only read from the lock-free ring buffer.
		func read(into destination: UnsafeMutableRawPointer, byteCount: Int) -> Int {
			guard byteCount > 0 else { return 0 }
			let r = readPos.load(ordering: .relaxed)
			let w = writePos.load(ordering: .acquiring)
			let available = Int(w - r)
			let aligned = min(byteCount, available)
			let toRead = aligned - (aligned % ringBytesPerFrame)
			guard toRead > 0 else { return 0 }
			
			let offset = Int(r & mask)
			let first = min(toRead, capacity - offset)
			memcpy(destination, storage.advanced(by: offset), first)
			if toRead > first {
				memcpy(destination.advanced(by: first), storage, toRead - first)
			}
			readPos.store(r + Int64(toRead), ordering: .releasing)
			return toRead
		}
		
		/// Resets ring buffer state. Must only be called while `seeking == true` and `inCallback == false`.
		func resetForSeek(toHALFrame frame: Int64) {
			readPos.store(0, ordering: .relaxed)
			writePos.store(0, ordering: .relaxed)
			framesPlayed.store(frame, ordering: .releasing)
			isEOF.store(false, ordering: .releasing)
			didFinish.store(false, ordering: .releasing)
		}
	}
	
	// MARK: - Background ExtAudioFile Decoder
	
	nonisolated private final class FileDecoder: @unchecked Sendable {
		private let extFile: ExtAudioFileRef
		private let fileSampleRate: Double
		private let halSampleRate: Double
		let durationSeconds: Double
		let clientChannels: Int
		let bytesPerSample: Int
		let ringBytesPerFrame: Int
		
		private let queue = DispatchQueue(label: "de.melgu.TidalSwift.exclusive-decoder", qos: .userInitiated)
		private let stopped = Atomic<Bool>(false)
		private let seekGeneration = Atomic<Int>(0)
		let lastReadError = Atomic<OSStatus>(noErr)
		private let decodeBuffer: UnsafeMutableRawPointer
		private let decodeFramesPerChunk: UInt32 = 4096
		private var timer: DispatchSourceTimer?
		
		init(fileURL: URL, halFormat: HALFormatResult) throws {
			var fileRef: ExtAudioFileRef?
			let openStatus = ExtAudioFileOpenURL(fileURL as CFURL, &fileRef)
			guard openStatus == noErr, let fileRef else {
				throw EngineError.fileOpenFailed(openStatus)
			}
			
			var fileASBD = AudioStreamBasicDescription()
			var asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
			_ = ExtAudioFileGetProperty(fileRef, kExtAudioFileProperty_FileDataFormat, &asbdSize, &fileASBD)
			
			var frameLength: Int64 = 0
			var frameSize = UInt32(MemoryLayout<Int64>.size)
			_ = ExtAudioFileGetProperty(fileRef, kExtAudioFileProperty_FileLengthFrames, &frameSize, &frameLength)
			
			let srcSampleRate = fileASBD.mSampleRate > 0 ? fileASBD.mSampleRate : halFormat.asbd.mSampleRate
			let fileChannels = max(1, Int(fileASBD.mChannelsPerFrame))
			let halChannels = max(1, Int(halFormat.asbd.mChannelsPerFrame))
			let halIsNonInterleaved = (halFormat.asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
			let slotBytes: Int
			if halIsNonInterleaved {
				slotBytes = max(1, Int(halFormat.asbd.mBytesPerFrame))
			} else {
				slotBytes = max(1, Int(halFormat.asbd.mBytesPerFrame) / halChannels)
			}
			
			// Up-mix mono files to stereo when the output device has >= 2 channels
			let outChannels = min(max(fileChannels, 2), halChannels)
			
			// Build an interleaved client ASBD matching the HAL's exact sample representation (Float32 / Int16 / Int24 / Int32)
			var clientASBD = halFormat.asbd
			clientASBD.mFormatFlags &= ~kAudioFormatFlagIsNonMixable
			clientASBD.mFormatFlags &= ~kAudioFormatFlagIsNonInterleaved
			clientASBD.mChannelsPerFrame = UInt32(outChannels)
			clientASBD.mBytesPerFrame = UInt32(slotBytes * outChannels)
			clientASBD.mBytesPerPacket = clientASBD.mBytesPerFrame
			clientASBD.mFramesPerPacket = 1
			
			let setStatus = ExtAudioFileSetProperty(
				fileRef,
				kExtAudioFileProperty_ClientDataFormat,
				UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
				&clientASBD
			)
			guard setStatus == noErr else {
				ExtAudioFileDispose(fileRef)
				throw EngineError.unsupportedClientFormat(setStatus)
			}
			
			self.extFile = fileRef
			self.fileSampleRate = srcSampleRate
			self.halSampleRate = halFormat.asbd.mSampleRate
			self.durationSeconds = frameLength > 0 ? Double(frameLength) / srcSampleRate : 0
			self.clientChannels = outChannels
			self.bytesPerSample = slotBytes
			self.ringBytesPerFrame = Int(clientASBD.mBytesPerFrame)
			self.decodeBuffer = UnsafeMutableRawPointer.allocate(
				byteCount: Int(decodeFramesPerChunk) * self.ringBytesPerFrame,
				alignment: 64
			)
		}
		
		deinit {
			decodeBuffer.deallocate()
			ExtAudioFileDispose(extFile)
		}
		
		func prepareAndPrefill(atSeconds seconds: Double, into context: HALRenderContext) throws {
			try queue.sync {
				let fileFrame = Int64((seconds * fileSampleRate).rounded())
				let halFrame = Int64((seconds * halSampleRate).rounded())
				_ = ExtAudioFileSeek(extFile, max(0, fileFrame))
				context.resetForSeek(toHALFrame: max(0, halFrame))
				lastReadError.store(noErr, ordering: .releasing)
				// Decode up to ~500 ms before starting the hardware clock
				let targetBytes = min(context.capacity / 2, Int(halSampleRate * 0.5) * ringBytesPerFrame)
				fillRingBuffer(context: context, maxBytes: targetBytes)
				let readErr = lastReadError.load(ordering: .acquiring)
				if readErr != noErr {
					throw EngineError.fileDecodeFailed(readErr)
				}
				if context.availableToRead == 0 && seconds + 0.25 < durationSeconds {
					throw EngineError.fileDecodeFailed(kAudioFileEndOfFileError)
				}
			}
		}
		
		func startDecodingLoop(into context: HALRenderContext) {
			let source = DispatchSource.makeTimerSource(queue: queue)
			source.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(5))
			source.setEventHandler { [weak self, weak context] in
				guard let self, let context, !self.stopped.load(ordering: .acquiring) else { return }
				if context.isEOF.load(ordering: .acquiring) { return }
				self.fillRingBuffer(context: context, maxBytes: context.availableToWrite)
			}
			timer = source
			source.resume()
		}
		
		func seek(toSeconds seconds: Double, halContext: HALRenderContext, completion: @escaping @Sendable () -> Void) {
			let generation = seekGeneration.wrappingAdd(1, ordering: .releasing).newValue
			queue.async { [weak self, weak halContext] in
				guard let self, let halContext, !self.stopped.load(ordering: .acquiring) else {
					completion()
					return
				}
				guard generation == self.seekGeneration.load(ordering: .acquiring) else {
					return
				}
				// Wait briefly if the IOProc is mid-callback before resetting pointers
				var attempts = 0
				while halContext.inCallback.load(ordering: .sequentiallyConsistent), attempts < 50 {
					usleep(200)
					attempts += 1
				}
				let fileFrame = Int64((seconds * self.fileSampleRate).rounded())
				let halFrame = Int64((seconds * self.halSampleRate).rounded())
				_ = ExtAudioFileSeek(self.extFile, max(0, fileFrame))
				halContext.resetForSeek(toHALFrame: max(0, halFrame))
				let targetBytes = min(halContext.capacity / 2, Int(self.halSampleRate * 0.35) * self.ringBytesPerFrame)
				self.fillRingBuffer(context: halContext, maxBytes: targetBytes)
				if generation == self.seekGeneration.load(ordering: .acquiring) {
					completion()
				}
			}
		}
		
		func stop() {
			stopped.store(true, ordering: .releasing)
			queue.sync {
				timer?.cancel()
				timer = nil
			}
		}
		
		private func fillRingBuffer(context: HALRenderContext, maxBytes: Int) {
			let chunkBytes = Int(decodeFramesPerChunk) * ringBytesPerFrame
			var remaining = maxBytes
			while remaining >= chunkBytes, !stopped.load(ordering: .acquiring) {
				var frames = decodeFramesPerChunk
				var bufferList = AudioBufferList(
					mNumberBuffers: 1,
					mBuffers: AudioBuffer(
						mNumberChannels: UInt32(clientChannels),
						mDataByteSize: UInt32(chunkBytes),
						mData: decodeBuffer
					)
				)
				let status = ExtAudioFileRead(extFile, &frames, &bufferList)
				if status != noErr {
					logger.error("ExtAudioFileRead failed: \(status)")
					lastReadError.store(status, ordering: .releasing)
					context.isEOF.store(true, ordering: .releasing)
					break
				}
				if frames == 0 {
					context.isEOF.store(true, ordering: .releasing)
					break
				}
				let bytesRead = Int(frames) * ringBytesPerFrame
				let written = context.write(from: decodeBuffer, byteCount: bytesRead)
				remaining -= written
				if written < bytesRead {
					break
				}
			}
		}
	}
}

/// Real-time CoreAudio HAL IOProc callback.
/// Runs on a real-time macOS audio thread: no allocations, no locks, no Swift actor checks.
nonisolated private func exclusiveHALIOProc(
	_ inDevice: AudioObjectID,
	_ inNow: UnsafePointer<AudioTimeStamp>,
	_ inInputData: UnsafePointer<AudioBufferList>,
	_ inInputTime: UnsafePointer<AudioTimeStamp>,
	_ outOutputData: UnsafeMutablePointer<AudioBufferList>,
	_ inOutputTime: UnsafePointer<AudioTimeStamp>,
	_ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
	let outputBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)
	
	func silenceAll() {
		for i in 0..<outputBuffers.count {
			if let ptr = outputBuffers[i].mData {
				memset(ptr, 0, Int(outputBuffers[i].mDataByteSize))
			}
		}
	}
	
	guard let inClientData else {
		silenceAll()
		return noErr
	}
	
	let context = Unmanaged<ExclusiveAudioEngine.HALRenderContext>.fromOpaque(inClientData).takeUnretainedValue()
	// Sequentially consistent with `seek`'s store of `seeking`, so a seek either sees this callback running or the
	// callback sees the seek, and the ring buffer is never reset under a read
	context.inCallback.store(true, ordering: .sequentiallyConsistent)
	defer { context.inCallback.store(false, ordering: .releasing) }
	
	guard context.playing.load(ordering: .acquiring),
		  !context.seeking.load(ordering: .sequentiallyConsistent),
		  outputBuffers.count > 0,
		  let firstData = outputBuffers[0].mData,
		  context.halBytesPerFrame > 0 else {
		silenceAll()
		return noErr
	}
	
	let firstBufBytes = Int(outputBuffers[0].mDataByteSize)
	let frameCount: Int
	if context.halIsNonInterleaved {
		frameCount = firstBufBytes / max(1, context.bytesPerSample)
	} else {
		frameCount = firstBufBytes / context.halBytesPerFrame
	}
	guard frameCount > 0 else {
		silenceAll()
		return noErr
	}
	
	let bytesNeeded = frameCount * context.ringBytesPerFrame
	let isDirectFastPath = !context.halIsNonInterleaved
		&& Int(outputBuffers[0].mNumberChannels) == context.clientChannels
		&& context.halBytesPerFrame == context.ringBytesPerFrame
	
	let bytesRead: Int
	if isDirectFastPath {
		// Fast path: direct bit-for-bit copy into HAL output buffer
		bytesRead = context.read(into: firstData, byteCount: bytesNeeded)
		if bytesRead < bytesNeeded {
			memset(firstData.advanced(by: bytesRead), 0, bytesNeeded - bytesRead)
		}
		for i in 1..<outputBuffers.count {
			if let ptr = outputBuffers[i].mData {
				memset(ptr, 0, Int(outputBuffers[i].mDataByteSize))
			}
		}
	} else {
		// General path: non-interleaved buffers or multi-channel hardware (> clientChannels)
		silenceAll()
		let clampedNeed = min(bytesNeeded, context.scratchCapacity)
		bytesRead = context.read(into: context.scratch, byteCount: clampedNeed)
		let framesRead = bytesRead / context.ringBytesPerFrame
		if framesRead > 0 {
			if context.halIsNonInterleaved {
				let channelsToCopy = min(context.clientChannels, outputBuffers.count)
				let bps = context.bytesPerSample
				let stride = context.ringBytesPerFrame
				for ch in 0..<channelsToCopy {
					guard let dst = outputBuffers[ch].mData else { continue }
					for f in 0..<framesRead {
						memcpy(
							dst.advanced(by: f * bps),
							context.scratch.advanced(by: f * stride + ch * bps),
							bps
						)
					}
				}
			} else {
				let dstStride = context.halBytesPerFrame
				let srcStride = context.ringBytesPerFrame
				let copyPerFrame = min(srcStride, dstStride)
				for f in 0..<framesRead {
					memcpy(
						firstData.advanced(by: f * dstStride),
						context.scratch.advanced(by: f * srcStride),
						copyPerFrame
					)
				}
			}
		}
	}
	
	let framesRendered = bytesRead / context.ringBytesPerFrame
	if framesRendered > 0 {
		_ = context.framesPlayed.wrappingAdd(Int64(framesRendered), ordering: .relaxed)
		// Both paths leave the frames just read in the ring's interleaved layout
		if let layout = context.bassLayout, TrackpadBass.shared.isEnabled.load(ordering: .relaxed) {
			let rendered = isDirectFastPath ? UnsafeRawPointer(firstData) : UnsafeRawPointer(context.scratch)
			context.bassFollower.consume(interleaved: rendered, frames: framesRendered, layout: layout)
		}
	}
	
	if framesRendered == 0 && context.isEOF.load(ordering: .acquiring) {
		context.didFinish.store(true, ordering: .releasing)
	}
	
	return noErr
}

/// Temporary on-disk cache for online tracks decoded by `ExclusiveAudioEngine` (keeps the last few tracks + prefetched next track).
final class ExclusiveTrackCache {
	private let directoryURL: URL
	private var accessOrder: [URL] = []
	/// Enough for the tracks around the current one, which Sonos groups have in their queue
	private let maxCachedFiles = 5
	
	init() {
		directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent("TondalExclusiveCache", isDirectory: true)
		cleanupAll()
		try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
	}
	
	@MainActor
	deinit {
		cleanupAll()
	}
	
	func fileURL(for trackID: Int, qualityKey: String, pathExtension: String) -> URL {
		directoryURL.appendingPathComponent("\(trackID)-\(qualityKey).\(pathExtension)")
	}
	
	func existingURL(for trackID: Int, qualityKey: String, pathExtension: String) -> URL? {
		let url = fileURL(for: trackID, qualityKey: qualityKey, pathExtension: pathExtension)
		guard FileManager.default.fileExists(atPath: url.path) else { return nil }
		recordAccess(url)
		return url
	}
	
	func markStored(_ url: URL) {
		recordAccess(url)
		evictIfNeeded(preserving: url)
	}
	
	func cleanupAll() {
		try? FileManager.default.removeItem(at: directoryURL)
		accessOrder.removeAll()
	}
	
	private func recordAccess(_ url: URL) {
		accessOrder.removeAll { $0 == url }
		accessOrder.append(url)
	}
	
	private func evictIfNeeded(preserving currentURL: URL) {
		while accessOrder.count > maxCachedFiles {
			guard let oldest = accessOrder.first, oldest != currentURL else { break }
			accessOrder.removeFirst()
			try? FileManager.default.removeItem(at: oldest)
		}
	}
}
#endif
