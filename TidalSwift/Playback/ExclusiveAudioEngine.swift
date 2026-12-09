//
//  ExclusiveAudioEngine.swift
//  TidalSwift
//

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
		case invalidStreamFormat
		case fileOpenFailed(OSStatus)
		case unsupportedClientFormat(OSStatus)
		case ioProcCreationFailed(OSStatus)
		case deviceStartFailed(OSStatus)
		
		var errorDescription: String? {
			switch self {
			case .noOutputStreams:
				"Audio device has no output streams"
			case .hogModeUnavailable(let status):
				"Exclusive hog mode unavailable (OSStatus \(status))"
			case .invalidStreamFormat:
				"Could not read device stream format"
			case .fileOpenFailed(let status):
				"Could not open audio file (OSStatus \(status))"
			case .unsupportedClientFormat(let status):
				"Could not match decoder format to device (OSStatus \(status))"
			case .ioProcCreationFailed(let status):
				"Could not register CoreAudio HAL IOProc (OSStatus \(status))"
			case .deviceStartFailed(let status):
				"Could not start CoreAudio device (OSStatus \(status))"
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
	
	private(set) var isLoaded: Bool = false
	private(set) var isPlaying: Bool = false
	private(set) var isHogActive: Bool = false
	private(set) var activeSession: SessionInfo?
	
	private var currentFileURL: URL?
	private var currentDeviceID: AudioDeviceID?
	private var currentTargetSampleRate: Double?
	private var currentTargetBitDepth: Int?
	private var savedMixableFormat: (streamID: AudioStreamID, format: AudioStreamBasicDescription)?
	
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
		stopAndRelease()
		
		// Probe file metadata first so we know exact duration and native rate/depth before hogging hardware
		let probe = try Self.probeFile(at: fileURL)
		currentFileURL = fileURL
		currentDeviceID = deviceID
		currentTargetSampleRate = targetSampleRate ?? probe.sampleRate
		currentTargetBitDepth = targetBitDepth ?? probe.bitDepth
		totalDurationSeconds = probe.durationSeconds
		pausedPositionSeconds = min(max(seconds, 0), probe.durationSeconds)
		isLoaded = true
		
		if startPlaying {
			return try await startHAL(fromSeconds: pausedPositionSeconds)
		} else {
			let info = SessionInfo(
				deviceID: deviceID,
				sampleRate: currentTargetSampleRate ?? probe.sampleRate,
				bitDepth: currentTargetBitDepth ?? probe.bitDepth ?? 16,
				isIntegerMode: false,
				isNonMixable: false,
				formatDescription: Self.formatSummary(sampleRate: currentTargetSampleRate ?? probe.sampleRate, bitDepth: currentTargetBitDepth ?? probe.bitDepth ?? 16, isFloat: false, isNonMixable: false),
				durationSeconds: probe.durationSeconds
			)
			activeSession = info
			return info
		}
	}
	
	/// Starts or resumes exclusive HAL playback from the current position.
	@discardableResult
	func play() async throws -> SessionInfo? {
		guard isLoaded else { return nil }
		if isPlaying, isHogActive, let activeSession {
			return activeSession
		}
		return try await startHAL(fromSeconds: pausedPositionSeconds)
	}
	
	/// Pauses playback, stops the HAL IOProc, and releases hog mode so other apps can use the audio device while paused.
	func pause() {
		guard isLoaded else { return }
		if let halContext {
			pausedPositionSeconds = halContext.currentTimeSeconds
		}
		isPlaying = false
		teardownHAL(restoreMixable: true)
	}
	
	/// Seeks to `seconds` with sample accuracy.
	func seek(toSeconds seconds: Double) {
		guard isLoaded else { return }
		let clamped = min(max(seconds, 0), totalDurationSeconds)
		pausedPositionSeconds = clamped
		guard let halContext, let decoder, isHogActive else {
			return
		}
		// Quiesce IOProc output (outputs silence) while resetting ring buffer and seeking decoder
		halContext.seeking.store(true, ordering: .releasing)
		decoder.seek(toSeconds: clamped, halContext: halContext) { [weak halContext] in
			halContext?.seeking.store(false, ordering: .releasing)
		}
	}
	
	/// Stops playback, tears down the HAL IOProc, releases hog mode, and clears the loaded file.
	func stopAndRelease() {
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
	
	private func startHAL(fromSeconds startSeconds: Double) async throws -> SessionInfo {
		guard let fileURL = currentFileURL, let deviceID = currentDeviceID else {
			throw EngineError.invalidStreamFormat
		}
		
		teardownHAL(restoreMixable: true)
		
		// 1. Acquire Exclusive Hog Mode for our PID
		try Self.acquireHogMode(on: deviceID)
		isHogActive = true
		
		do {
			// 2. Configure physical stream format (preferring non-mixable Integer PCM when available)
			let configResult = await Self.configureExclusiveFormat(
				on: deviceID,
				targetSampleRate: currentTargetSampleRate,
				targetBitDepth: currentTargetBitDepth
			)
			savedMixableFormat = configResult.previousMixableFormat
			
			// 3. Read the exact HAL virtual stream format that AudioDeviceCreateIOProcID will hand us
			guard let halFormat = Self.activeHALFormat(on: deviceID) else {
				throw EngineError.invalidStreamFormat
			}
			
			// 4. Open ExtAudioFile configured to decode directly into the HAL's exact PCM layout
			let fileDecoder = try FileDecoder(fileURL: fileURL, halFormat: halFormat)
			totalDurationSeconds = fileDecoder.durationSeconds
			let clampedStart = min(max(startSeconds, 0), fileDecoder.durationSeconds)
			
			// 5. Create real-time render context & lock-free ring buffer (4 MiB)
			let context = HALRenderContext(
				ringCapacityBytes: 4 * 1024 * 1024,
				halSampleRate: halFormat.asbd.mSampleRate,
				clientChannels: fileDecoder.clientChannels,
				bytesPerSample: fileDecoder.bytesPerSample,
				ringBytesPerFrame: fileDecoder.ringBytesPerFrame,
				halBytesPerFrame: Int(halFormat.asbd.mBytesPerFrame),
				halIsNonInterleaved: (halFormat.asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
			)
			
			// Pre-fill ring buffer before starting the HAL clock so the first render cycle has zero underrun
			fileDecoder.prepareAndPrefill(atSeconds: clampedStart, into: context)
			
			// 6. Register raw CoreAudio HAL IOProc directly on the AudioDeviceID
			var procID: AudioDeviceIOProcID?
			let contextPointer = Unmanaged.passUnretained(context).toOpaque()
			let createStatus = AudioDeviceCreateIOProcID(deviceID, exclusiveHALIOProc, contextPointer, &procID)
			guard createStatus == noErr, let procID else {
				throw EngineError.ioProcCreationFailed(createStatus)
			}
			
			self.decoder = fileDecoder
			self.halContext = context
			self.ioProcID = procID
			installAliveListener(on: deviceID)
			
			// 7. Start continuous background decoding and start the hardware audio clock
			context.playing.store(true, ordering: .releasing)
			fileDecoder.startDecodingLoop(into: context)
			
			let startStatus = AudioDeviceStart(deviceID, procID)
			guard startStatus == noErr else {
				throw EngineError.deviceStartFailed(startStatus)
			}
			
			isPlaying = true
			startMonitorTask()
			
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
		} catch {
			teardownHAL(restoreMixable: true)
			throw error
		}
	}
	
	private func teardownHAL(restoreMixable: Bool) {
		monitorTask?.cancel()
		monitorTask = nil
		removeAliveListener()
		
		// Mute IOProc first before stopping the hardware clock to prevent pops
		if let halContext {
			halContext.playing.store(false, ordering: .releasing)
		}
		
		if let deviceID = currentDeviceID, let ioProcID {
			AudioDeviceStop(deviceID, ioProcID)
			AudioDeviceDestroyIOProcID(deviceID, ioProcID)
		}
		ioProcID = nil
		
		// Stop and drain the decoder queue before releasing halContext (which the IOProc no longer references)
		decoder?.stop()
		decoder = nil
		halContext = nil
		
		if restoreMixable, let saved = savedMixableFormat {
			Self.restorePhysicalFormat(saved.format, on: saved.streamID)
			savedMixableFormat = nil
		}
		
		if isHogActive, let deviceID = currentDeviceID {
			Self.releaseHogMode(on: deviceID)
		}
		isHogActive = false
	}
	
	private func startMonitorTask() {
		monitorTask?.cancel()
		monitorTask = Task { [weak self] in
			while !Task.isCancelled {
				try? await Task.sleep(for: .milliseconds(100))
				guard let self, let context = self.halContext else { break }
				if context.didFinish.load(ordering: .acquiring) {
					self.pausedPositionSeconds = self.totalDurationSeconds
					self.isPlaying = false
					self.onTrackFinished?()
					break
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
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyDeviceIsAlive,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var alive: UInt32 = 0
		var size = UInt32(MemoryLayout<UInt32>.size)
		let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &alive)
		return status == noErr && alive != 0
	}
	
	nonisolated private static func acquireHogMode(on deviceID: AudioDeviceID) throws {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyHogMode,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var currentPID: pid_t = -1
		var size = UInt32(MemoryLayout<pid_t>.size)
		let myPID = getpid()
		
		if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &currentPID) == noErr,
		   currentPID == myPID {
			return
		}
		
		var pid = myPID
		let setStatus = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &pid)
		guard setStatus == noErr else {
			throw EngineError.hogModeUnavailable(setStatus)
		}
		
		// Verify the driver actually granted hog ownership to our PID
		currentPID = -1
		let verifyStatus = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &currentPID)
		guard verifyStatus == noErr, currentPID == myPID else {
			throw EngineError.hogModeUnavailable(verifyStatus == noErr ? kAudioDevicePermissionsError : verifyStatus)
		}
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
		
		var virtualAddr = AudioObjectPropertyAddress(
			mSelector: kAudioStreamPropertyVirtualFormat,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var virtualASBD = AudioStreamBasicDescription()
		var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
		if AudioObjectGetPropertyData(streamID, &virtualAddr, 0, nil, &size, &virtualASBD) != noErr {
			var devAddr = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyStreamFormat,
				mScope: kAudioDevicePropertyScopeOutput,
				mElement: kAudioObjectPropertyElementMain
			)
			size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
			guard AudioObjectGetPropertyData(deviceID, &devAddr, 0, nil, &size, &virtualASBD) == noErr else {
				return nil
			}
		}
		
		var physicalAddr = AudioObjectPropertyAddress(
			mSelector: kAudioStreamPropertyPhysicalFormat,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var physicalASBD = virtualASBD
		size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
		_ = AudioObjectGetPropertyData(streamID, &physicalAddr, 0, nil, &size, &physicalASBD)
		
		guard virtualASBD.mSampleRate > 0, virtualASBD.mChannelsPerFrame > 0, virtualASBD.mBytesPerFrame > 0 else {
			return nil
		}
		return HALFormatResult(asbd: virtualASBD, physicalFormat: physicalASBD)
	}
	
	private struct FormatConfigResult {
		let previousMixableFormat: (streamID: AudioStreamID, format: AudioStreamBasicDescription)?
	}
	
	/// Negotiates the hardware stream's physical format for exclusive playback, preferring non-mixable Integer PCM.
	private static func configureExclusiveFormat(
		on deviceID: AudioDeviceID,
		targetSampleRate: Double?,
		targetBitDepth: Int?
	) async -> FormatConfigResult {
		let streamIDs = outputStreamIDs(on: deviceID)
		guard let streamID = streamIDs.first else {
			return FormatConfigResult(previousMixableFormat: nil)
		}
		
		let physicalFormats = availablePhysicalFormats(on: streamID)
		let currentPhysical = currentPhysicalFormat(on: streamID)
		var savedMixable: (AudioStreamID, AudioStreamBasicDescription)?
		
		// Pick the best supported rate using exact/integer-multiple preference
		let availableRates = playableSampleRates(on: deviceID, formats: physicalFormats, bitDepth: targetBitDepth)
		let matchedRate = targetSampleRate.flatMap { rate in
			rate > 0 ? bestMatchingSampleRate(for: rate, supported: availableRates) : nil
		}
		
		var expectedRate = matchedRate
		var expectedFormat: AudioStreamBasicDescription?
		
		if var best = bestExclusivePhysicalFormat(from: physicalFormats, targetRate: matchedRate, targetBitDepth: targetBitDepth) {
			if let matchedRate, matchedRate > 0, format(best, supportsRate: matchedRate, in: physicalFormats) {
				best.mSampleRate = matchedRate
			}
			let isBestNonMixable = (best.mFormatFlags & kAudioFormatFlagIsNonMixable) != 0
			if isBestNonMixable, let currentPhysical, (currentPhysical.mFormatFlags & kAudioFormatFlagIsNonMixable) == 0 {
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
				var address = AudioObjectPropertyAddress(
					mSelector: kAudioStreamPropertyPhysicalFormat,
					mScope: kAudioObjectPropertyScopeGlobal,
					mElement: kAudioObjectPropertyElementMain
				)
				let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
				var mutableBest = best
				let status = AudioObjectSetPropertyData(streamID, &address, 0, nil, size, &mutableBest)
				if status == noErr {
					expectedFormat = best
					expectedRate = best.mSampleRate
				} else {
					logger.warning("Setting exclusive physical format failed (\(status)); falling back to nominal rate")
					savedMixable = nil
				}
			}
		}
		
		// If we didn't switch via physical format, switch nominal sample rate directly
		if expectedFormat == nil, let matchedRate, matchedRate > 0 {
			let currentRate = nominalSampleRate(on: deviceID)
			if abs(currentRate - matchedRate) >= 1.0 {
				var rate = matchedRate
				var address = AudioObjectPropertyAddress(
					mSelector: kAudioDevicePropertyNominalSampleRate,
					mScope: kAudioObjectPropertyScopeGlobal,
					mElement: kAudioObjectPropertyElementMain
				)
				let size = UInt32(MemoryLayout<Float64>.size)
				_ = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &rate)
			}
		}
		
		// Wait briefly for the DAC hardware clock and stream format to settle before starting IOProc
		if expectedFormat != nil || expectedRate != nil {
			for _ in 0..<24 {
				let rateOK: Bool
				if let expectedRate, expectedRate > 0 {
					rateOK = abs(nominalSampleRate(on: deviceID) - expectedRate) < 1.0
				} else {
					rateOK = true
				}
				let formatOK: Bool
				if let expectedFormat, let current = currentPhysicalFormat(on: streamID) {
					formatOK = current.mBitsPerChannel == expectedFormat.mBitsPerChannel
						&& current.mFormatFlags == expectedFormat.mFormatFlags
				} else {
					formatOK = true
				}
				if rateOK && formatOK {
					break
				}
				try? await Task.sleep(for: .milliseconds(15))
			}
		}
		
		return FormatConfigResult(previousMixableFormat: savedMixable)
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
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyStreams,
			mScope: kAudioDevicePropertyScopeOutput,
			mElement: kAudioObjectPropertyElementMain
		)
		var size: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
			return []
		}
		let count = Int(size) / MemoryLayout<AudioStreamID>.size
		guard count > 0 else { return [] }
		var ids = [AudioStreamID](repeating: 0, count: count)
		let status = ids.withUnsafeMutableBytes { bytes -> OSStatus in
			guard let base = bytes.baseAddress else { return kAudioHardwareUnspecifiedError }
			var bufSize = UInt32(bytes.count)
			return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &bufSize, base)
		}
		return status == noErr ? ids : []
	}
	
	nonisolated private static func availablePhysicalFormats(on streamID: AudioStreamID) -> [AudioStreamRangedDescription] {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioStreamPropertyAvailablePhysicalFormats,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var size: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(streamID, &address, 0, nil, &size) == noErr, size > 0 else {
			return []
		}
		let count = Int(size) / MemoryLayout<AudioStreamRangedDescription>.size
		guard count > 0 else { return [] }
		var descriptions = [AudioStreamRangedDescription](repeating: AudioStreamRangedDescription(), count: count)
		let status = descriptions.withUnsafeMutableBytes { bytes -> OSStatus in
			guard let base = bytes.baseAddress else { return kAudioHardwareUnspecifiedError }
			var bufSize = UInt32(bytes.count)
			return AudioObjectGetPropertyData(streamID, &address, 0, nil, &bufSize, base)
		}
		return status == noErr ? descriptions : []
	}
	
	nonisolated private static func currentPhysicalFormat(on streamID: AudioStreamID) -> AudioStreamBasicDescription? {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioStreamPropertyPhysicalFormat,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var asbd = AudioStreamBasicDescription()
		var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
		guard AudioObjectGetPropertyData(streamID, &address, 0, nil, &size, &asbd) == noErr else {
			return nil
		}
		return asbd
	}
	
	nonisolated private static func nominalSampleRate(on deviceID: AudioDeviceID) -> Double {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyNominalSampleRate,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var rate: Float64 = 0
		var size = UInt32(MemoryLayout<Float64>.size)
		guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &rate) == noErr else {
			return 0
		}
		return rate
	}
	
	nonisolated private static func availableNominalSampleRates(on deviceID: AudioDeviceID) -> [Double] {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var size: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
			return []
		}
		let count = Int(size) / MemoryLayout<AudioValueRange>.size
		guard count > 0 else { return [] }
		var ranges = [AudioValueRange](repeating: AudioValueRange(), count: count)
		let status = ranges.withUnsafeMutableBytes { bytes -> OSStatus in
			guard let base = bytes.baseAddress else { return kAudioHardwareUnspecifiedError }
			var bufSize = UInt32(bytes.count)
			return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &bufSize, base)
		}
		guard status == noErr else { return [] }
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
			halIsNonInterleaved: Bool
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
		
		func prepareAndPrefill(atSeconds seconds: Double, into context: HALRenderContext) {
			queue.sync {
				let fileFrame = Int64((seconds * fileSampleRate).rounded())
				let halFrame = Int64((seconds * halSampleRate).rounded())
				_ = ExtAudioFileSeek(extFile, max(0, fileFrame))
				context.resetForSeek(toHALFrame: max(0, halFrame))
				// Decode up to ~500 ms before starting the hardware clock
				let targetBytes = min(context.capacity / 2, Int(halSampleRate * 0.5) * ringBytesPerFrame)
				fillRingBuffer(context: context, maxBytes: targetBytes)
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
				while halContext.inCallback.load(ordering: .acquiring), attempts < 50 {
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
	context.inCallback.store(true, ordering: .releasing)
	defer { context.inCallback.store(false, ordering: .releasing) }
	
	guard context.playing.load(ordering: .acquiring),
		  !context.seeking.load(ordering: .acquiring),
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
	private let maxCachedFiles = 3
	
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
