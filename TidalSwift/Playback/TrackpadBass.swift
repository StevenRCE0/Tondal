import Foundation
import OSLog

#if canImport(AppKit)
import AppKit
import AVFoundation
import AudioToolbox
import MediaToolbox
import Synchronization

nonisolated private let logger = Logger(category: "TrackpadBass")

/// Easter egg: plays the low band of whatever is playing on the Force Touch trackpad's haptic motor.
///
/// The audio paths feed a ``BassFollower``, which low-passes the signal and publishes its envelope and pitch.
/// A driver thread turns those into short sine bursts through the private MultitouchSupport actuation API.
nonisolated final class TrackpadBass: @unchecked Sendable {
	static let shared = TrackpadBass()

	let isEnabled = Atomic<Bool>(false)
	private let level = Atomic<UInt32>(0)
	private let frequency = Atomic<UInt32>(0)
	private let publishedAt = Atomic<UInt64>(0)
	private let generation = Atomic<Int>(0)
	private let gain = Atomic<UInt32>(Float(1).bitPattern)

	/// Scales every burst, 1 being the follower's own strength
	func setGain(_ value: Float) {
		gain.store(value.bitPattern, ordering: .relaxed)
	}

	private init() {}

	func publish(level: Float, frequency: Float) {
		self.level.store(level.bitPattern, ordering: .relaxed)
		self.frequency.store(frequency.bitPattern, ordering: .relaxed)
		publishedAt.store(mach_absolute_time(), ordering: .releasing)
	}

	/// Flips the easter egg, returning false when the trackpad can't play it
	func toggle() -> Bool {
		let wanted = !isEnabled.load(ordering: .acquiring)
		return setEnabled(wanted) == wanted
	}

	/// Returns whether the trackpad is now playing the bass
	@discardableResult
	func setEnabled(_ enabled: Bool) -> Bool {
		guard enabled != isEnabled.load(ordering: .acquiring) else { return enabled }
		let current = generation.add(1, ordering: .acquiringAndReleasing).newValue
		guard enabled else {
			isEnabled.store(false, ordering: .releasing)
			return false
		}
		guard let motor = HapticMotor.shared else {
			logger.warning("No Force Touch actuator available")
			return false
		}
		isEnabled.store(true, ordering: .releasing)
		let thread = Thread { [self] in
			drive(motor: motor, generation: current)
		}
		thread.name = "TrackpadBass"
		thread.qualityOfService = .userInteractive
		thread.start()
		return true
	}

	private func drive(motor: HapticMotor, generation current: Int) {
		for hz in [45.0, 70.0, 110.0] {
			motor.play(hz: hz, seconds: 0.06, level: 0.9)
			Self.wait(seconds: 0.07)
		}
		var peak: Float = 0.01
		var last = mach_absolute_time()
		while generation.load(ordering: .acquiring) == current {
			let now = mach_absolute_time()
			let dt = Float(Self.seconds(now - last))
			last = now
			var level = Float(bitPattern: level.load(ordering: .relaxed))
			let pitch = Float(bitPattern: frequency.load(ordering: .relaxed))
			let stamp = publishedAt.load(ordering: .acquiring)
			// Nothing feeds the follower while paused, so a stale value means silence
			if stamp == 0 || now < stamp || Self.seconds(now - stamp) > 0.08 {
				level = 0
			}
			// Slow automatic gain, so quiet masters still move the trackpad
			peak = max(level, peak * expf(-dt / 4), 0.003)
			let normalized = level / peak
			let strength = min(1, powf(max(0, (normalized - 0.25) / 0.75), 1.5) * Float(bitPattern: gain.load(ordering: .relaxed)))
			// The song's own pitch, unclamped; outside the bass range it's noise, not a note
			let hasPitch = pitch >= 20 && pitch <= 300
			let hz = hasPitch ? Double(pitch) : 60
			// Whole cycles, so back-to-back bursts join without a phase jump
			let burst = max(1, (0.025 * hz).rounded()) / hz
			if hasPitch && strength > 0.03 && level > 0.001 {
				motor.play(hz: hz, seconds: burst, level: strength)
			}
			mach_wait_until(now + Self.ticks(seconds: burst))
		}
		motor.play(hz: 50, seconds: 0.04, level: 0.7)
	}

	private static let timebase: mach_timebase_info_data_t = {
		var info = mach_timebase_info_data_t()
		mach_timebase_info(&info)
		return info
	}()

	private static func seconds(_ ticks: UInt64) -> Double {
		Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
	}

	private static func ticks(seconds: Double) -> UInt64 {
		UInt64(seconds * 1_000_000_000 * Double(timebase.denom) / Double(timebase.numer))
	}

	private static func wait(seconds: Double) {
		mach_wait_until(mach_absolute_time() + ticks(seconds: seconds))
	}
}

// MARK: - Settings

/// What the audio options show of the easter egg: whether it's on, and how strongly it plays
@MainActor
@Observable
final class TrackpadBassSettings {
	static let shared = TrackpadBassSettings()
	private static let strengthKey = "trackpadBassStrength"

	private(set) var isActive = false
	var strength: Double {
		didSet {
			UserDefaults.standard.set(strength, forKey: Self.strengthKey)
			TrackpadBass.shared.setGain(Float(strength))
		}
	}

	private init() {
		strength = UserDefaults.standard.object(forKey: Self.strengthKey) as? Double ?? 1
		TrackpadBass.shared.setGain(Float(strength))
	}

	/// Flips the easter egg, returning false when the trackpad can't play it
	func toggle() -> Bool {
		let succeeded = TrackpadBass.shared.toggle()
		isActive = TrackpadBass.shared.isEnabled.load(ordering: .acquiring)
		return succeeded
	}
}

// MARK: - AVPlayer Tap

extension TrackpadBass {
	/// Taps `item`'s audio while the easter egg is on, and removes the tap once it is off
	@MainActor
	func attach(to item: AVPlayerItem) async {
		guard isEnabled.load(ordering: .acquiring) else {
			if item.audioMix != nil {
				item.audioMix = nil
			}
			return
		}
		guard item.audioMix == nil,
			  let mix = await Self.makeAudioMix(for: item.asset),
			  isEnabled.load(ordering: .acquiring)
		else { return }
		item.audioMix = mix
	}

	private static func makeAudioMix(for asset: AVAsset) async -> sending AVAudioMix? {
		guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
		let box = Unmanaged.passRetained(TapBox())
		var callbacks = MTAudioProcessingTapCallbacks(
			version: kMTAudioProcessingTapCallbacksVersion_0,
			clientInfo: box.toOpaque(),
			init: bassTapInit,
			finalize: bassTapFinalize,
			prepare: bassTapPrepare,
			unprepare: nil,
			process: bassTapProcess
		)
		var tap: MTAudioProcessingTap?
		guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
			  let tap
		else {
			box.release()
			return nil
		}
		let parameters = AVMutableAudioMixInputParameters(track: track)
		parameters.audioTapProcessor = tap
		let mix = AVMutableAudioMix()
		mix.inputParameters = [parameters]
		return mix
	}
}

nonisolated private final class TapBox: @unchecked Sendable {
	let follower = BassFollower()
	var layout: BassSampleLayout?
}

nonisolated private func bassTapInit(
	_ tap: MTAudioProcessingTap,
	_ clientInfo: UnsafeMutableRawPointer?,
	_ storageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
	storageOut.pointee = clientInfo
}

nonisolated private func bassTapFinalize(_ tap: MTAudioProcessingTap) {
	Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

nonisolated private func bassTapPrepare(
	_ tap: MTAudioProcessingTap,
	_ maxFrames: CMItemCount,
	_ format: UnsafePointer<AudioStreamBasicDescription>
) {
	let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
	let asbd = format.pointee
	let interleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
	box.layout = BassSampleLayout(
		formatFlags: asbd.mFormatFlags,
		bitsPerChannel: Int(asbd.mBitsPerChannel),
		bytesPerSample: interleaved ? Int(asbd.mBytesPerFrame) / max(1, Int(asbd.mChannelsPerFrame)) : Int(asbd.mBytesPerFrame),
		channels: Int(asbd.mChannelsPerFrame),
		frameStride: Int(asbd.mBytesPerFrame),
		sampleRate: asbd.mSampleRate
	)
}

nonisolated private func bassTapProcess(
	_ tap: MTAudioProcessingTap,
	_ numberFrames: CMItemCount,
	_ flags: MTAudioProcessingTapFlags,
	_ bufferList: UnsafeMutablePointer<AudioBufferList>,
	_ numberFramesOut: UnsafeMutablePointer<CMItemCount>,
	_ flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
	guard MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferList, flagsOut, nil, numberFramesOut) == noErr,
		  TrackpadBass.shared.isEnabled.load(ordering: .relaxed)
	else { return }
	let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
	guard let layout = box.layout else { return }
	box.follower.consume(UnsafeMutableAudioBufferListPointer(bufferList), frames: Int(numberFramesOut.pointee), layout: layout)
}

// MARK: - Bass Follower

/// How the samples a ``BassFollower`` reads are laid out
nonisolated struct BassSampleLayout: Sendable {
	enum Encoding: Sendable {
		case float32
		case float64
		case int16
		case int24
		case int32(scale: Float)
	}

	let encoding: Encoding
	let bytesPerSample: Int
	let channels: Int
	let frameStride: Int
	let sampleRate: Double

	init?(formatFlags: AudioFormatFlags, bitsPerChannel: Int, bytesPerSample: Int, channels: Int, frameStride: Int, sampleRate: Double) {
		guard channels > 0, sampleRate > 0 else { return nil }
		if (formatFlags & kAudioFormatFlagIsFloat) != 0 {
			switch bytesPerSample {
			case 4: encoding = .float32
			case 8: encoding = .float64
			default: return nil
			}
		} else {
			switch bytesPerSample {
			case 2: encoding = .int16
			case 3: encoding = .int24
			case 4:
				let lowAligned24 = bitsPerChannel == 24 && (formatFlags & kAudioFormatFlagIsAlignedHigh) == 0
				encoding = .int32(scale: lowAligned24 ? 1 / 8_388_608 : 1 / 2_147_483_648)
			default: return nil
			}
		}
		self.bytesPerSample = bytesPerSample
		self.channels = channels
		self.frameStride = frameStride
		self.sampleRate = sampleRate
	}

	func sample(_ pointer: UnsafeRawPointer, at offset: Int) -> Float {
		switch encoding {
		case .float32:
			return pointer.loadUnaligned(fromByteOffset: offset, as: Float.self)
		case .float64:
			return Float(pointer.loadUnaligned(fromByteOffset: offset, as: Double.self))
		case .int16:
			return Float(pointer.loadUnaligned(fromByteOffset: offset, as: Int16.self)) / 32_768
		case .int24:
			let bytes = pointer.advanced(by: offset).assumingMemoryBound(to: UInt8.self)
			let raw = Int32(bitPattern: UInt32(bytes[0]) << 8 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 24)
			return Float(raw) / 2_147_483_648
		case .int32(let scale):
			return Float(pointer.loadUnaligned(fromByteOffset: offset, as: Int32.self)) * scale
		}
	}
}

/// Follows the low band of one audio stream. Owned by a single real-time thread: no locks, no allocations.
nonisolated final class BassFollower: @unchecked Sendable {
	private static let cutoff = 140.0
	private static let hopSeconds = 0.01

	private var sampleRate = 0.0
	private var first = Biquad()
	private var second = Biquad()
	private var envelope = 0.0
	private var attack = 0.0
	private var release = 0.0
	private var positive = true
	private var sinceRise = 0
	private var period = 1.0
	private var hopLength = 1
	private var hopRemaining = 1

	func consume(interleaved pointer: UnsafeRawPointer, frames: Int, layout: BassSampleLayout) {
		configure(for: layout.sampleRate)
		let gain = 1 / Float(layout.channels)
		for frame in 0..<frames {
			let base = frame * layout.frameStride
			var mono: Float = 0
			for channel in 0..<layout.channels {
				mono += layout.sample(pointer, at: base + channel * layout.bytesPerSample)
			}
			process(Double(mono * gain))
		}
	}

	func consume(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, layout: BassSampleLayout) {
		guard buffers.count > 0 else { return }
		if buffers.count == 1 {
			if let data = buffers[0].mData {
				consume(interleaved: data, frames: frames, layout: layout)
			}
			return
		}
		configure(for: layout.sampleRate)
		let gain = 1 / Float(buffers.count)
		for frame in 0..<frames {
			var mono: Float = 0
			for buffer in buffers {
				if let data = buffer.mData {
					mono += layout.sample(data, at: frame * layout.bytesPerSample)
				}
			}
			process(Double(mono * gain))
		}
	}

	private func configure(for rate: Double) {
		guard rate != sampleRate else { return }
		sampleRate = rate
		first = Biquad(lowPass: Self.cutoff, sampleRate: rate)
		second = first
		attack = 1 - exp(-1 / (0.004 * rate))
		release = 1 - exp(-1 / (0.12 * rate))
		period = rate / 60
		hopLength = max(1, Int(Self.hopSeconds * rate))
		hopRemaining = hopLength
	}

	private func process(_ x: Double) {
		let y = second.process(first.process(x))
		let magnitude = abs(y)
		envelope += (magnitude > envelope ? attack : release) * (magnitude - envelope)
		// Pitch from the time between rising edges, with a Schmitt trigger so noise around zero doesn't count
		let threshold = envelope * 0.15
		sinceRise += 1
		if positive && y < -threshold {
			positive = false
		} else if !positive && y > threshold {
			positive = true
			if Double(sinceRise) < sampleRate / 20 {
				period += 0.3 * (Double(sinceRise) - period)
			}
			sinceRise = 0
		}
		hopRemaining -= 1
		guard hopRemaining <= 0 else { return }
		hopRemaining = hopLength
		TrackpadBass.shared.publish(level: Float(envelope), frequency: Float(sampleRate / period))
	}
}

nonisolated private struct Biquad {
	private var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
	private var z1 = 0.0, z2 = 0.0

	init() {}

	init(lowPass cutoff: Double, sampleRate: Double) {
		let w0 = 2 * Double.pi * cutoff / sampleRate
		let alpha = sin(w0) / (2 * 0.7071)
		let cosW0 = cos(w0)
		let a0 = 1 + alpha
		b0 = (1 - cosW0) / 2 / a0
		b1 = (1 - cosW0) / a0
		b2 = b0
		a1 = -2 * cosW0 / a0
		a2 = (1 - alpha) / a0
	}

	mutating func process(_ x: Double) -> Double {
		let y = b0 * x + z1
		z1 = b1 * x - a1 * y + z2
		z2 = b2 * x - a2 * y
		return y
	}
}

// MARK: - Haptic Motor

/// The Force Touch trackpad's actuator, through MultitouchSupport's private API (after os6/nospeaker)
nonisolated private final class HapticMotor: @unchecked Sendable {
	private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
	private typealias GetDeviceID = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
	private typealias IsBuiltIn = @convention(c) (UnsafeMutableRawPointer) -> Bool
	private typealias ActuatorCreate = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
	private typealias ActuatorOpen = @convention(c) (CFTypeRef) -> Int32
	private typealias ActuationCreate = @convention(c) (CFDictionary, Int32) -> UnsafeMutableRawPointer?
	private typealias ActuationActuate = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32, Float, Float) -> Int32

	static let shared = HapticMotor()

	private let actuator: CFTypeRef
	private let createActuation: ActuationCreate
	private let actuate: ActuationActuate

	private init?() {
		guard let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW) else {
			return nil
		}
		func symbol<T>(_ name: String, _ type: T.Type) -> T? {
			dlsym(handle, name).map { unsafeBitCast($0, to: type) }
		}
		guard let createList = symbol("MTDeviceCreateList", CreateList.self),
			  let getDeviceID = symbol("MTDeviceGetDeviceID", GetDeviceID.self),
			  let isBuiltIn = symbol("MTDeviceIsBuiltIn", IsBuiltIn.self),
			  let createActuator = symbol("MTActuatorCreateFromDeviceID", ActuatorCreate.self),
			  let openActuator = symbol("MTActuatorOpen", ActuatorOpen.self),
			  let createActuation = symbol("MTActuationCreateFromDictionary", ActuationCreate.self),
			  let actuate = symbol("MTActuationActuate", ActuationActuate.self),
			  let devices = createList()?.takeRetainedValue() as? [AnyObject]
		else { return nil }
		let candidates = devices
			.map { Unmanaged.passUnretained($0).toOpaque() }
			.sorted { isBuiltIn($0) && !isBuiltIn($1) }
		for device in candidates {
			var id: UInt64 = 0
			guard getDeviceID(device, &id) == 0,
				  let actuator = createActuator(id)?.takeRetainedValue(),
				  openActuator(actuator) == 0
			else { continue }
			self.actuator = actuator
			self.createActuation = createActuation
			self.actuate = actuate
			return
		}
		return nil
	}

	func play(hz: Double, seconds: Double, level: Float) {
		let milliseconds = seconds * 1000
		let shape: [String: Any] = [
			"BaseWaveform": ["Type": "Gaussian", "Amplitude": 0.0, "DurationMS": milliseconds],
			"Tones": [["Type": "Sine", "Amplitude": 1.0, "DurationMS": milliseconds, "DelayMS": 0.0, "FrequencykHz": hz / 1000]],
		]
		guard let actuation = createActuation(shape as CFDictionary, 0) else { return }
		_ = actuate(actuation, Unmanaged.passUnretained(actuator).toOpaque(), 0, min(1, max(0, level)), 0)
		Unmanaged<AnyObject>.fromOpaque(actuation).release()
	}
}

// MARK: - Trigger

/// Typing "dasbass" anywhere outside a text field toggles the easter egg
@MainActor
enum TrackpadBassTrigger {
	private static var monitor: Any?
	private static var typed = ""
	private static let word = "dasbass"

	static func install(toggle: @escaping @MainActor () -> Void) {
		guard monitor == nil else { return }
		monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
			guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
				  !(event.window?.firstResponder is NSText),
				  let characters = event.charactersIgnoringModifiers?.lowercased()
			else {
				typed = ""
				return event
			}
			typed = String((typed + characters).suffix(word.count))
			if typed == word {
				typed = ""
				toggle()
			}
			return event
		}
	}
}
#endif
