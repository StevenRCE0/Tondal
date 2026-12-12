import Foundation
import OSLog
#if canImport(AppKit)
import CoreAudio
import AudioToolbox
#endif

private let logger = Logger(category: "AudioDeviceManager")

nonisolated struct AudioOutputDevice: Identifiable, Hashable, Sendable {
	let id: UInt32
	let uid: String
	let name: String
	let manufacturer: String
	let transportType: String
	let supportsVolumeControl: Bool
	let supportedSampleRates: [Double]
	let currentSampleRate: Double
	let bitDepths: [String]
	let currentBitDepth: String?
	let channelCount: Int
	
	var iconName: String {
		let lowerName = name.lowercased()
		if lowerName.contains("headphone") || lowerName.contains("airpods") {
			return "headphones"
		} else if transportType == "Built-In" {
			return "laptopcomputer"
		} else if transportType == "USB" || transportType == "Thunderbolt" {
			return "hifispeaker"
		} else {
			return "speaker.wave.2"
		}
	}
	
	var channelLayoutDescription: String {
		switch channelCount {
		case 1: "Mono"
		case 2: "Stereo"
		case 6: "5.1 Surround"
		case 8: "7.1 Surround"
		default: "\(channelCount) Channels"
		}
	}
}

@Observable
final class AudioDeviceManager {
	private static let selectedDeviceUIDKey = "AudioDeviceManager.selectedDeviceUID"
	private static let directModeKey = "AudioDeviceManager.isDirectModeEnabled"
	private static let exclusiveModeKey = "AudioDeviceManager.isExclusiveModeEnabled"
	
	private(set) var outputDevices: [AudioOutputDevice] = []
	private(set) var systemDefaultDeviceUID: String?
	private(set) var activeStreamSampleRate: Double?
	private(set) var activeStreamBitDepth: Int?
	private(set) var isHogModeActive: Bool = false
	private(set) var isIntegerModeActive: Bool = false
	private(set) var isNonMixableActive: Bool = false
	private(set) var activeHALFormatDescription: String?
	private(set) var exclusiveModeError: String?
	
	var shouldUseExclusiveHAL: Bool {
		#if canImport(AppKit)
		isDirectModeEnabled && isExclusiveModeEnabled
		#else
		false
		#endif
	}
	
	var selectedDeviceUID: String? {
		didSet {
			UserDefaults.standard.set(selectedDeviceUID, forKey: Self.selectedDeviceUIDKey)
			onDeviceSelectionChange?(resolvedOutputDeviceUID)
		}
	}
	
	var isDirectModeEnabled: Bool {
		didSet {
			UserDefaults.standard.set(isDirectModeEnabled, forKey: Self.directModeKey)
			if !isDirectModeEnabled {
				releaseHogMode()
			}
			onDirectModeChange?(isDirectModeEnabled)
		}
	}
	
	var isExclusiveModeEnabled: Bool {
		didSet {
			UserDefaults.standard.set(isExclusiveModeEnabled, forKey: Self.exclusiveModeKey)
			if !isExclusiveModeEnabled {
				releaseHogMode()
			}
			onExclusiveModeChange?(isExclusiveModeEnabled)
		}
	}
	
	/// The UID to pass to `AVPlayer.audioOutputDeviceUniqueID`, or `nil` for system default
	/// when no device is selected or the selected device is currently disconnected.
	var resolvedOutputDeviceUID: String? {
		guard let selectedDeviceUID,
			  outputDevices.contains(where: { $0.uid == selectedDeviceUID }) else {
			return nil
		}
		return selectedDeviceUID
	}
	
	var activeDevice: AudioOutputDevice? {
		if let selectedDeviceUID,
		   let matched = outputDevices.first(where: { $0.uid == selectedDeviceUID }) {
			return matched
		}
		if let systemDefaultDeviceUID,
		   let defaultMatch = outputDevices.first(where: { $0.uid == systemDefaultDeviceUID }) {
			return defaultMatch
		}
		return outputDevices.first
	}
	
	@ObservationIgnored var onDeviceSelectionChange: ((String?) -> Void)?
	@ObservationIgnored var onDirectModeChange: ((Bool) -> Void)?
	@ObservationIgnored var onExclusiveModeChange: ((Bool) -> Void)?
	@ObservationIgnored private var hoggedDeviceID: UInt32?
	#if canImport(AppKit)
	@ObservationIgnored private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
	@ObservationIgnored private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
	/// Format changes apply asynchronously, and other apps can make them too
	@ObservationIgnored private var formatListenerBlock: AudioObjectPropertyListenerBlock?
	@ObservationIgnored private var formatListenerObjects: [(AudioObjectID, AudioObjectPropertySelector)] = []
	@ObservationIgnored private var formatListenerDeviceID: AudioDeviceID?
	#endif
	
	init() {
		self.selectedDeviceUID = UserDefaults.standard.string(forKey: Self.selectedDeviceUIDKey)
		self.isDirectModeEnabled = UserDefaults.standard.bool(forKey: Self.directModeKey)
		self.isExclusiveModeEnabled = UserDefaults.standard.bool(forKey: Self.exclusiveModeKey)
		#if canImport(AppKit)
		self.systemDefaultDeviceUID = Self.fetchDefaultOutputDeviceUID()
		self.outputDevices = Self.fetchOutputDevices()
		self.observeFormat(of: self.activeDevice)
		#endif
		installListeners()
	}
	
	@MainActor
	deinit {
		releaseHogMode()
		removeListeners()
	}
	
	func select(device: AudioOutputDevice) {
		if selectedDeviceUID != device.uid {
			releaseHogMode()
			selectedDeviceUID = device.uid
		}
	}
	
	@ObservationIgnored private var refreshTask: Task<Void, Never>?
	
	func refreshDevices() {
		#if canImport(AppKit)
		refreshTask?.cancel()
		refreshTask = Task { [weak self] in
			let (defaultUID, devices) = await Self.loadAudioDevices()
			guard !Task.isCancelled, let self else { return }
			let previousResolvedUID = self.resolvedOutputDeviceUID
			self.systemDefaultDeviceUID = defaultUID
			self.outputDevices = devices
			let newResolvedUID = self.resolvedOutputDeviceUID
			self.observeFormat(of: self.activeDevice)
			if newResolvedUID != previousResolvedUID {
				self.onDeviceSelectionChange?(newResolvedUID)
			}
		}
		#endif
	}
	
	/// Matches the output hardware sample rate and physical bit depth to the stream's format when Direct Mode is enabled
	/// and AVPlayer is rendering. When Exclusive HAL Mode is active, `ExclusiveAudioEngine` owns the hardware format and hog lock.
	func prepareForPlayback(streamSampleRate: Double?, streamBitDepth: Int? = nil, isPlaying: Bool) {
		activeStreamSampleRate = streamSampleRate
		activeStreamBitDepth = streamBitDepth
		#if canImport(AppKit)
		if isHogModeActive {
			return
		}
		guard isDirectModeEnabled, let device = activeDevice else {
			releaseHogMode()
			return
		}
		
		// Only ever ask for a rate the hardware can play, so a 192 kHz stream on a 96 kHz device gets 96 kHz
		let matchedRate = streamSampleRate.flatMap { rate in
			rate > 0 ? bestMatchingSampleRate(for: rate, supported: playableSampleRates(on: device, bitDepth: streamBitDepth)) : nil
		}
		var formatSetsRate = false
		var changed = setStreamFormatIfNeeded(
			targetRate: matchedRate,
			targetBitDepth: streamBitDepth,
			on: device,
			setsRate: &formatSetsRate
		)
		// A physical format that carries the rate already switched it. Setting the nominal rate on top of it, before the HAL
		// applied the format, makes it pick the rate's default format again, which undoes the bit depth.
		if !formatSetsRate, let matchedRate, setSampleRateIfNeeded(matchedRate, on: device) {
			changed = true
		}
		if changed {
			refreshDevices()
		}
		#endif
	}
	
	func updatePlaybackState(isPlaying: Bool) {
		#if canImport(AppKit)
		if !isPlaying && !isHogModeActive {
			releaseHogMode()
		}
		#endif
	}
	
	func updateExclusiveEngineState(
		hogActive: Bool,
		integerMode: Bool,
		nonMixable: Bool = false,
		formatDescription: String?,
		error: String?
	) {
		isHogModeActive = hogActive
		isIntegerModeActive = integerMode
		isNonMixableActive = nonMixable
		activeHALFormatDescription = formatDescription
		exclusiveModeError = error
		if hogActive {
			refreshDevices()
		}
	}
	
	/// True when Direct Mode is on, so the app must leave samples untouched (no software gain).
	var usesBitPerfectVolume: Bool {
		#if canImport(AppKit)
		isDirectModeEnabled
		#else
		false
		#endif
	}
	
	/// Reads the active device's hardware output volume (0...1), or nil if it has none.
	func hardwareVolume() -> Float? {
		#if canImport(AppKit)
		guard let device = activeDevice else { return nil }
		for element in Self.volumeElements(on: device.id) {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyVolumeScalar,
				mScope: kAudioDevicePropertyScopeOutput,
				mElement: element
			)
			var value: Float32 = 0
			var size = UInt32(MemoryLayout<Float32>.size)
			if AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &value) == noErr {
				return value
			}
		}
		#endif
		return nil
	}
	
	/// Sets the active device's hardware output volume. Returns false if the device has no settable volume.
	@discardableResult
	func setHardwareVolume(_ volume: Float) -> Bool {
		#if canImport(AppKit)
		guard let device = activeDevice else { return false }
		var value = Float32(min(max(volume, 0), 1))
		var didSet = false
		for element in Self.volumeElements(on: device.id) {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyVolumeScalar,
				mScope: kAudioDevicePropertyScopeOutput,
				mElement: element
			)
			var settable: DarwinBoolean = false
			guard AudioObjectIsPropertySettable(device.id, &address, &settable) == noErr, settable.boolValue else {
				continue
			}
			let size = UInt32(MemoryLayout<Float32>.size)
			if AudioObjectSetPropertyData(device.id, &address, 0, nil, size, &value) == noErr {
				didSet = true
			}
		}
		return didSet
		#else
		return false
		#endif
	}
	
	/// Sets the active device's output mute, which leaves its volume as it is. Returns false if the device has no settable mute.
	@discardableResult
	func setHardwareMute(_ muted: Bool) -> Bool {
		#if canImport(AppKit)
		guard let device = activeDevice else { return false }
		var value: UInt32 = muted ? 1 : 0
		var didSet = false
		for element in [kAudioObjectPropertyElementMain, 1, 2] {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyMute,
				mScope: kAudioDevicePropertyScopeOutput,
				mElement: element
			)
			var settable: DarwinBoolean = false
			guard AudioObjectHasProperty(device.id, &address),
				  AudioObjectIsPropertySettable(device.id, &address, &settable) == noErr, settable.boolValue else {
				continue
			}
			if AudioObjectSetPropertyData(device.id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr {
				didSet = true
			}
		}
		return didSet
		#else
		return false
		#endif
	}
	
	/// Clears the active device's output mute, where it has a settable one.
	func unmuteHardware() {
		#if canImport(AppKit)
		guard let device = activeDevice else { return }
		for element in [kAudioObjectPropertyElementMain, 1, 2] {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyMute,
				mScope: kAudioDevicePropertyScopeOutput,
				mElement: element
			)
			guard AudioObjectHasProperty(device.id, &address) else {
				continue
			}
			var muted: UInt32 = 0
			var size = UInt32(MemoryLayout<UInt32>.size)
			var settable: DarwinBoolean = false
			guard AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &muted) == noErr, muted != 0,
				  AudioObjectIsPropertySettable(device.id, &address, &settable) == noErr, settable.boolValue else {
				continue
			}
			var unmuted: UInt32 = 0
			let status = AudioObjectSetPropertyData(device.id, &address, 0, nil, size, &unmuted)
			if status == noErr {
				logger.info("Unmuted device \(device.id) (element \(element))")
			} else {
				logger.warning("Could not unmute device \(device.id) (element \(element)): \(status)")
			}
		}
		#endif
	}
	
	func releaseHogMode() {
		#if canImport(AppKit)
		if let deviceID = hoggedDeviceID {
			var pid: pid_t = -1
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioDevicePropertyHogMode,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			let size = UInt32(MemoryLayout<pid_t>.size)
			let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &pid)
			if status != noErr {
				logger.debug("Release hog mode status: \(status)")
			}
			hoggedDeviceID = nil
		}
		isHogModeActive = false
		isIntegerModeActive = false
		isNonMixableActive = false
		activeHALFormatDescription = nil
		exclusiveModeError = nil
		#endif
	}
	
	#if canImport(AppKit)
	private func acquireHogMode(on deviceID: AudioDeviceID) {
		if hoggedDeviceID == deviceID && isHogModeActive {
			return
		}
		if hoggedDeviceID != nil && hoggedDeviceID != deviceID {
			releaseHogMode()
		}
		var pid = getpid()
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyHogMode,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let size = UInt32(MemoryLayout<pid_t>.size)
		let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &pid)
		if status == noErr {
			hoggedDeviceID = deviceID
			isHogModeActive = true
			logger.debug("Acquired exclusive hog mode on device \(deviceID)")
		} else {
			logger.debug("Could not acquire hog mode on device \(deviceID): \(status)")
			isHogModeActive = false
		}
	}
	
	/// - Parameter matchedRate: A rate the device supports, from `bestMatchingSampleRate`
	@discardableResult
	private func setSampleRateIfNeeded(_ matchedRate: Double, on device: AudioOutputDevice) -> Bool {
		// The device list is a snapshot, which a physical format switch just before can have outdated
		if abs(Self.nominalSampleRate(on: device.id) - matchedRate) < 1.0 {
			return false
		}
		var rate = matchedRate
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyNominalSampleRate,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let size = UInt32(MemoryLayout<Float64>.size)
		let status = AudioObjectSetPropertyData(device.id, &address, 0, nil, size, &rate)
		if status == noErr {
			logger.info("Switched sample rate of \(device.name, privacy: .public) to \(matchedRate) Hz")
			return true
		} else {
			logger.error("Failed to switch sample rate of \(device.name, privacy: .public) to \(matchedRate) Hz: \(status)")
			return false
		}
	}
	
	/// `setsRate` tells whether a format was set that has the target rate
	/// - Parameter matchedRate: A rate the device supports, from `bestMatchingSampleRate`
	private func setStreamFormatIfNeeded(targetRate matchedRate: Double?, targetBitDepth: Int?, on device: AudioOutputDevice, setsRate: inout Bool) -> Bool {
		let streamIDs = Self.outputStreamIDs(on: device.id)
		guard !streamIDs.isEmpty else { return false }
		
		var didChange = false
		for streamID in streamIDs {
			let physicalFormats = Self.physicalFormats(on: streamID)
			guard !physicalFormats.isEmpty,
				  let currentFormat = Self.currentPhysicalFormat(on: streamID) else {
				continue
			}
			guard var bestFormat = bestMatchingPhysicalFormat(
				from: physicalFormats,
				targetRate: matchedRate,
				targetBitDepth: targetBitDepth
			) else {
				continue
			}
			var formatHasRate = false
			if let matchedRate, matchedRate > 0, Self.format(bestFormat, supportsRate: matchedRate, in: physicalFormats) {
				bestFormat.mSampleRate = matchedRate
				formatHasRate = true
			}
			let rateChanged = abs(currentFormat.mSampleRate - bestFormat.mSampleRate) >= 1.0
			let depthChanged = currentFormat.mBitsPerChannel != bestFormat.mBitsPerChannel
				|| currentFormat.mFormatFlags != bestFormat.mFormatFlags
				|| currentFormat.mFormatID != bestFormat.mFormatID
			guard rateChanged || depthChanged else { continue }
			
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioStreamPropertyPhysicalFormat,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
			let status = AudioObjectSetPropertyData(streamID, &address, 0, nil, size, &bestFormat)
			if status == noErr {
				didChange = true
				setsRate = setsRate || formatHasRate
				logger.info("Switched physical format of \(device.name, privacy: .public) to \(Self.formatLabel(for: bestFormat), privacy: .public) @ \(bestFormat.mSampleRate) Hz")
			} else {
				logger.error("Failed to switch physical format of \(device.name, privacy: .public): \(status)")
			}
		}
		return didChange
	}
	
	private func bestMatchingPhysicalFormat(
		from formats: [AudioStreamRangedDescription],
		targetRate: Double?,
		targetBitDepth: Int?
	) -> AudioStreamBasicDescription? {
		let pcmFormats = formats.filter { $0.mFormat.mFormatID == kAudioFormatLinearPCM }
		let pool = pcmFormats.isEmpty ? formats : pcmFormats
		guard !pool.isEmpty else { return nil }
		
		let ratePool: [AudioStreamRangedDescription]
		if let targetRate, targetRate > 0 {
			let matchingRate = pool.filter { desc in
				let minRate = desc.mSampleRateRange.mMinimum
				let maxRate = desc.mSampleRateRange.mMaximum
				if minRate == 0 && maxRate == 0 {
					return abs(desc.mFormat.mSampleRate - targetRate) < 1.0
				}
				return targetRate >= minRate - 1.0 && targetRate <= maxRate + 1.0
			}
			ratePool = matchingRate.isEmpty ? pool : matchingRate
		} else {
			ratePool = pool
		}
		
		let desiredBits = targetBitDepth ?? 0
		let sorted = ratePool.sorted { lhs, rhs in
			let lBits = Int(lhs.mFormat.mBitsPerChannel)
			let rBits = Int(rhs.mFormat.mBitsPerChannel)
			let lFloat = (lhs.mFormat.mFormatFlags & kAudioFormatFlagIsFloat) != 0
			let rFloat = (rhs.mFormat.mFormatFlags & kAudioFormatFlagIsFloat) != 0
			
			if desiredBits > 0 {
				let lMeets = lBits >= desiredBits
				let rMeets = rBits >= desiredBits
				if lMeets != rMeets {
					return lMeets
				}
				if lMeets && rMeets {
					if lBits != rBits {
						return lBits < rBits
					}
					if lFloat != rFloat {
						return !lFloat
					}
					return lhs.mFormat.mChannelsPerFrame > rhs.mFormat.mChannelsPerFrame
				}
			}
			
			if lBits != rBits {
				return lBits > rBits
			}
			if lFloat != rFloat {
				return !lFloat
			}
			return lhs.mFormat.mChannelsPerFrame > rhs.mFormat.mChannelsPerFrame
		}
		return sorted.first?.mFormat
	}
	
	/// Whether one of the ranged formats with the same layout as `format` covers the rate
	private static func format(_ format: AudioStreamBasicDescription, supportsRate rate: Double, in formats: [AudioStreamRangedDescription]) -> Bool {
		formats.contains { desc in
			guard desc.mFormat.mFormatID == format.mFormatID,
				  desc.mFormat.mFormatFlags == format.mFormatFlags,
				  desc.mFormat.mBitsPerChannel == format.mBitsPerChannel,
				  desc.mFormat.mChannelsPerFrame == format.mChannelsPerFrame else {
				return false
			}
			let minRate = desc.mSampleRateRange.mMinimum
			let maxRate = desc.mSampleRateRange.mMaximum
			if minRate == 0 && maxRate == 0 {
				return abs(desc.mFormat.mSampleRate - rate) < 1.0
			}
			return rate >= minRate - 1.0 && rate <= maxRate + 1.0
		}
	}
	
	/// The rate to ask the hardware for, in order of preference:
	/// 1. the stream's own rate
	/// 2. the highest rate it divides down to evenly: 96 kHz for 192 kHz, 88.2 kHz for 176.4 kHz,
	///    so a device that tops out lower gets a clean 2:1 conversion instead of the nearest rate
	/// 3. the lowest rate it multiplies up to evenly: 88.2 kHz for 44.1 kHz
	/// 4. the highest rate below it, then the lowest above it
	private func bestMatchingSampleRate(for targetRate: Double, supported: [Double]) -> Double? {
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
	
	/// The device's nominal rates that a physical format of its output can play, at the stream's bit depth if possible.
	/// A device can list a nominal rate, like 192 kHz, that none of its formats, or none at 24 bit, reach.
	private func playableSampleRates(on device: AudioOutputDevice, bitDepth: Int?) -> [Double] {
		let formats = Self.outputStreamIDs(on: device.id).flatMap { Self.physicalFormats(on: $0) }
		let pcmFormats = formats.filter { $0.mFormat.mFormatID == kAudioFormatLinearPCM }
		let pool = pcmFormats.isEmpty ? formats : pcmFormats
		let deepEnough = pool.filter { Int($0.mFormat.mBitsPerChannel) >= (bitDepth ?? 0) }
		let candidates = deepEnough.isEmpty ? pool : deepEnough
		
		let nominalRates = device.supportedSampleRates.isEmpty
			? Self.standardSampleRates
			: device.supportedSampleRates
		guard !candidates.isEmpty else {
			return device.supportedSampleRates
		}
		let playable = nominalRates.filter { rate in
			candidates.contains { Self.description($0, covers: rate) }
		}
		return playable.isEmpty ? device.supportedSampleRates : playable
	}
	
	nonisolated private static let standardSampleRates: [Double] = [44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000]
	
	nonisolated private static func description(_ desc: AudioStreamRangedDescription, covers rate: Double) -> Bool {
		let minRate = desc.mSampleRateRange.mMinimum
		let maxRate = desc.mSampleRateRange.mMaximum
		if minRate == 0 && maxRate == 0 {
			return abs(desc.mFormat.mSampleRate - rate) < 1.0
		}
		return rate >= minRate - 1.0 && rate <= maxRate + 1.0
	}
	
	private func installListeners() {
		var devicesAddress = AudioObjectPropertyAddress(
			mSelector: kAudioHardwarePropertyDevices,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
			Task { @MainActor in
				self?.refreshDevices()
			}
		}
		devicesListenerBlock = devicesBlock
		AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, DispatchQueue.main, devicesBlock)
		
		var defaultAddress = AudioObjectPropertyAddress(
			mSelector: kAudioHardwarePropertyDefaultOutputDevice,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let defaultBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
			Task { @MainActor in
				self?.refreshDevices()
			}
		}
		defaultDeviceListenerBlock = defaultBlock
		AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, DispatchQueue.main, defaultBlock)
	}
	
	/// Refreshes the device info when the active device's sample rate or physical format changes
	private func observeFormat(of device: AudioOutputDevice?) {
		guard device?.id != formatListenerDeviceID else {
			return
		}
		removeFormatListeners()
		guard let device else {
			return
		}
		let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
			Task { @MainActor in
				self?.refreshDevices()
			}
		}
		var objects: [(AudioObjectID, AudioObjectPropertySelector)] = [(device.id, kAudioDevicePropertyNominalSampleRate)]
		for streamID in Self.outputStreamIDs(on: device.id) {
			objects.append((streamID, kAudioStreamPropertyPhysicalFormat))
		}
		for (object, selector) in objects {
			var address = AudioObjectPropertyAddress(
				mSelector: selector,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			AudioObjectAddPropertyListenerBlock(object, &address, DispatchQueue.main, block)
		}
		formatListenerBlock = block
		formatListenerObjects = objects
		formatListenerDeviceID = device.id
	}
	
	private func removeFormatListeners() {
		if let formatListenerBlock {
			for (object, selector) in formatListenerObjects {
				var address = AudioObjectPropertyAddress(
					mSelector: selector,
					mScope: kAudioObjectPropertyScopeGlobal,
					mElement: kAudioObjectPropertyElementMain
				)
				AudioObjectRemovePropertyListenerBlock(object, &address, DispatchQueue.main, formatListenerBlock)
			}
		}
		formatListenerBlock = nil
		formatListenerObjects = []
		formatListenerDeviceID = nil
	}
	
	private func removeListeners() {
		removeFormatListeners()
		if let devicesListenerBlock {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioHardwarePropertyDevices,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, devicesListenerBlock)
		}
		if let defaultDeviceListenerBlock {
			var address = AudioObjectPropertyAddress(
				mSelector: kAudioHardwarePropertyDefaultOutputDevice,
				mScope: kAudioObjectPropertyScopeGlobal,
				mElement: kAudioObjectPropertyElementMain
			)
			AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, defaultDeviceListenerBlock)
		}
	}
	
	@concurrent
	private static func loadAudioDevices() async -> (String?, [AudioOutputDevice]) {
		let defaultUID = fetchDefaultOutputDeviceUID()
		let devices = fetchOutputDevices()
		return (defaultUID, devices)
	}
	
	nonisolated private static func fetchDefaultOutputDeviceUID() -> String? {
		var deviceID = AudioDeviceID(0)
		var size = UInt32(MemoryLayout<AudioDeviceID>.size)
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioHardwarePropertyDefaultOutputDevice,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
		guard status == noErr, deviceID != kAudioDeviceUnknown else { return nil }
		return stringProperty(selector: kAudioDevicePropertyDeviceUID, on: deviceID)
	}
	
	nonisolated private static func fetchOutputDevices() -> [AudioOutputDevice] {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioHardwarePropertyDevices,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var size: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
			  size > 0 else {
			return []
		}
		let count = Int(size) / MemoryLayout<AudioDeviceID>.size
		guard count > 0 else { return [] }
		var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
		let status = deviceIDs.withUnsafeMutableBytes { bytes -> OSStatus in
			guard let baseAddress = bytes.baseAddress else { return kAudioHardwareUnspecifiedError }
			var bufferSize = UInt32(bytes.count)
			return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &bufferSize, baseAddress)
		}
		guard status == noErr else {
			return []
		}
		
		return deviceIDs.compactMap { deviceID in
			let channels = outputChannelCount(on: deviceID)
			guard channels > 0 else { return nil }
			guard let uid = stringProperty(selector: kAudioDevicePropertyDeviceUID, on: deviceID),
				  let name = stringProperty(selector: kAudioDevicePropertyDeviceNameCFString, on: deviceID) else {
				return nil
			}
			let manufacturer = stringProperty(selector: kAudioDevicePropertyDeviceManufacturerCFString, on: deviceID) ?? "Unknown"
			let transport = transportTypeName(on: deviceID)
			let volumeSupported = supportsVolume(on: deviceID)
			let sampleRates = availableSampleRates(on: deviceID)
			let currentRate = nominalSampleRate(on: deviceID)
			let depths = bitDepthDescriptions(on: deviceID)
			let currentDepth = currentBitDepthDescription(on: deviceID)
			
			return AudioOutputDevice(
				id: deviceID,
				uid: uid,
				name: name,
				manufacturer: manufacturer,
				transportType: transport,
				supportsVolumeControl: volumeSupported,
				supportedSampleRates: sampleRates,
				currentSampleRate: currentRate,
				bitDepths: depths,
				currentBitDepth: currentDepth,
				channelCount: channels
			)
		}
	}
	
	nonisolated private static func outputChannelCount(on deviceID: AudioDeviceID) -> Int {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyStreamConfiguration,
			mScope: kAudioDevicePropertyScopeOutput,
			mElement: kAudioObjectPropertyElementMain
		)
		var size: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
			  Int(size) >= MemoryLayout<AudioBufferList>.size else {
			return 0
		}
		let rawPointer = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
		defer { rawPointer.deallocate() }
		guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, rawPointer) == noErr else {
			return 0
		}
		let bufferList = rawPointer.assumingMemoryBound(to: AudioBufferList.self)
		let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
		return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
	}
	
	nonisolated private static func stringProperty(selector: AudioObjectPropertySelector, on deviceID: AudioDeviceID) -> String? {
		var address = AudioObjectPropertyAddress(
			mSelector: selector,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var rawPtr: UnsafeMutableRawPointer?
		var size = UInt32(MemoryLayout<UnsafeMutableRawPointer?>.size)
		let status = withUnsafeMutablePointer(to: &rawPtr) { ptr in
			AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
		}
		guard status == noErr, let rawPtr else { return nil }
		let cfString = Unmanaged<CFString>.fromOpaque(rawPtr).takeRetainedValue()
		return cfString as String
	}
	
	nonisolated private static func transportTypeName(on deviceID: AudioDeviceID) -> String {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyTransportType,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var transport: UInt32 = 0
		var size = UInt32(MemoryLayout<UInt32>.size)
		guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport) == noErr else {
			return "Unknown"
		}
		switch transport {
		case kAudioDeviceTransportTypeBuiltIn: return "Built-In"
		case kAudioDeviceTransportTypeUSB: return "USB"
		case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"
		case kAudioDeviceTransportTypeDisplayPort: return "DisplayPort"
		case kAudioDeviceTransportTypeHDMI: return "HDMI"
		case kAudioDeviceTransportTypeThunderbolt: return "Thunderbolt"
		case kAudioDeviceTransportTypeAirPlay: return "AirPlay"
		case kAudioDeviceTransportTypeVirtual: return "Virtual"
		case kAudioDeviceTransportTypeAggregate: return "Aggregate"
		default: return "Audio Device"
		}
	}
	
	nonisolated private static func supportsVolume(on deviceID: AudioDeviceID) -> Bool {
		!volumeElements(on: deviceID).isEmpty
	}
	
	/// The main volume element if present, otherwise the individual channel elements (1, 2).
	nonisolated private static func volumeElements(on deviceID: AudioDeviceID) -> [AudioObjectPropertyElement] {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyVolumeScalar,
			mScope: kAudioDevicePropertyScopeOutput,
			mElement: kAudioObjectPropertyElementMain
		)
		if AudioObjectHasProperty(deviceID, &address) {
			return [kAudioObjectPropertyElementMain]
		}
		var channels: [AudioObjectPropertyElement] = []
		for element: AudioObjectPropertyElement in [1, 2] {
			address.mElement = element
			if AudioObjectHasProperty(deviceID, &address) {
				channels.append(element)
			}
		}
		return channels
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
	
	nonisolated private static func availableSampleRates(on deviceID: AudioDeviceID) -> [Double] {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var size: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
			  size > 0 else {
			return []
		}
		let count = Int(size) / MemoryLayout<AudioValueRange>.size
		guard count > 0 else { return [] }
		var ranges = [AudioValueRange](repeating: AudioValueRange(), count: count)
		let status = ranges.withUnsafeMutableBytes { bytes -> OSStatus in
			guard let baseAddress = bytes.baseAddress else { return kAudioHardwareUnspecifiedError }
			var bufferSize = UInt32(bytes.count)
			return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &bufferSize, baseAddress)
		}
		guard status == noErr else {
			return []
		}
		var result = Set<Double>()
		for range in ranges {
			if abs(range.mMinimum - range.mMaximum) < 1.0 {
				result.insert(range.mMinimum)
			} else {
				for rate in standardSampleRates where rate >= range.mMinimum && rate <= range.mMaximum {
					result.insert(rate)
				}
			}
		}
		return result.sorted()
	}
	
	nonisolated private static func outputStreamIDs(on deviceID: AudioDeviceID) -> [AudioStreamID] {
		var address = AudioObjectPropertyAddress(
			mSelector: kAudioDevicePropertyStreams,
			mScope: kAudioDevicePropertyScopeOutput,
			mElement: kAudioObjectPropertyElementMain
		)
		var size: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
			  size > 0 else {
			return []
		}
		let count = Int(size) / MemoryLayout<AudioStreamID>.size
		guard count > 0 else { return [] }
		var streamIDs = [AudioStreamID](repeating: 0, count: count)
		let streamStatus = streamIDs.withUnsafeMutableBytes { bytes -> OSStatus in
			guard let baseAddress = bytes.baseAddress else { return kAudioHardwareUnspecifiedError }
			var bufferSize = UInt32(bytes.count)
			return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &bufferSize, baseAddress)
		}
		return streamStatus == noErr ? streamIDs : []
	}
	
	nonisolated private static func physicalFormats(on streamID: AudioStreamID) -> [AudioStreamRangedDescription] {
		var formatAddress = AudioObjectPropertyAddress(
			mSelector: kAudioStreamPropertyAvailablePhysicalFormats,
			mScope: kAudioObjectPropertyScopeGlobal,
			mElement: kAudioObjectPropertyElementMain
		)
		var formatSize: UInt32 = 0
		guard AudioObjectGetPropertyDataSize(streamID, &formatAddress, 0, nil, &formatSize) == noErr,
			  formatSize > 0 else {
			return []
		}
		let formatCount = Int(formatSize) / MemoryLayout<AudioStreamRangedDescription>.size
		guard formatCount > 0 else { return [] }
		var descriptions = [AudioStreamRangedDescription](repeating: AudioStreamRangedDescription(), count: formatCount)
		let formatStatus = descriptions.withUnsafeMutableBytes { bytes -> OSStatus in
			guard let baseAddress = bytes.baseAddress else { return kAudioHardwareUnspecifiedError }
			var bufferSize = UInt32(bytes.count)
			return AudioObjectGetPropertyData(streamID, &formatAddress, 0, nil, &bufferSize, baseAddress)
		}
		return formatStatus == noErr ? descriptions : []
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
	
	nonisolated private static func formatLabel(for asbd: AudioStreamBasicDescription) -> String {
		let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
		let bits = asbd.mBitsPerChannel
		return isFloat ? "\(bits)-Bit Float" : "\(bits)-Bit"
	}
	
	nonisolated private static func currentBitDepthDescription(on deviceID: AudioDeviceID) -> String? {
		guard let streamID = outputStreamIDs(on: deviceID).first,
			  let asbd = currentPhysicalFormat(on: streamID),
			  asbd.mBitsPerChannel > 0 else {
			return nil
		}
		return formatLabel(for: asbd)
	}
	
	nonisolated private static func bitDepthDescriptions(on deviceID: AudioDeviceID) -> [String] {
		guard let streamID = outputStreamIDs(on: deviceID).first else {
			return []
		}
		let descriptions = physicalFormats(on: streamID)
		guard !descriptions.isEmpty else {
			return ["32-Bit Float"]
		}
		
		var labels = Set<String>()
		for desc in descriptions {
			let asbd = desc.mFormat
			if asbd.mBitsPerChannel > 0 {
				labels.insert(formatLabel(for: asbd))
			}
		}
		return labels.sorted()
	}
	#else
	private func installListeners() {}
	private func removeListeners() {}
	private func observeFormat(of device: AudioOutputDevice?) {}
	#endif
}
