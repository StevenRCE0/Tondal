import Foundation

/// Tells what was done on the speakers from regular samples of the group's state
nonisolated struct SonosTransportTracker {
	enum Transport {
		case playing, buffering, paused, stopped
	}
	
	enum Item {
		case current, previous, next, foreign
	}
	
	struct Sample {
		var item: Item
		var transport: Transport?
		var position: Double
		/// 0 if the group doesn't know it
		var duration: Double
	}
	
	/// Groups reset their position when they stop, so a stop this close to the end counts as finished
	private static let endTolerance = 3.0
	private static let jumpTolerance = 2.5
	/// How long a group may still report the state from before a command
	private static let settleTime = Duration.milliseconds(1500)
	
	private(set) var isPlaying = false
	private(set) var isStopped = true
	private(set) var position: Double
	private(set) var duration: Double
	/// When `position` was right, while it's advancing
	private var advancingSince: ContinuousClock.Instant?
	private var settledAt: ContinuousClock.Instant?
	
	init(position: Double = 0, duration: Double = 0) {
		self.position = position
		self.duration = duration
	}
	
	/// The group went on to this track by itself
	mutating func adopt(isPlaying: Bool, isStopped: Bool, at now: ContinuousClock.Instant) {
		self.isPlaying = isPlaying
		self.isStopped = isStopped
		advancingSince = isPlaying ? now : nil
	}
	
	/// The group carried out a command, so it plays on from now, which its state may not show yet
	mutating func settle(at now: ContinuousClock.Instant) {
		if advancingSince != nil {
			advancingSince = now
		}
		settledAt = now + Self.settleTime
	}
	
	mutating func play(at now: ContinuousClock.Instant) {
		isPlaying = true
		isStopped = false
		advancingSince = now
		settledAt = now + Self.settleTime
	}
	
	mutating func pause(at now: ContinuousClock.Instant) {
		position = estimatedPosition(at: now)
		isPlaying = false
		advancingSince = nil
		settledAt = now + Self.settleTime
	}
	
	mutating func seek(to seconds: Double, at now: ContinuousClock.Instant) {
		position = seconds
		advancingSince = isPlaying ? now : nil
		settledAt = now + Self.settleTime
	}
	
	/// Playing couldn't start, so the next try has to restore the position
	mutating func playFailed() {
		isPlaying = false
		isStopped = true
		advancingSince = nil
	}
	
	mutating func observe(_ sample: Sample, at now: ContinuousClock.Instant) -> SonosTransportEvent? {
		let isSettling = settledAt.map { now < $0 } ?? false
		guard sample.item != .foreign else {
			guard !isSettling else { return nil }
			position = estimatedPosition(at: now)
			isPlaying = false
			isStopped = true
			advancingSince = nil
			return .takenOver
		}
		guard let transport = sample.transport else { return nil }
		if isSettling, isPlaying != (transport == .playing || transport == .buffering) {
			return nil
		}
		if sample.item != .current {
			return isSettling ? nil : observeSkip(to: sample.item, transport: transport, at: now)
		}
		if sample.duration > 0 {
			duration = sample.duration
		}
		
		switch transport {
		case .playing:
			let hasJumped = abs(sample.position - estimatedPosition(at: now)) > Self.jumpTolerance
			if hasJumped, isSettling {
				position = estimatedPosition(at: now)
				advancingSince = now
				return .progressed(jumped: false)
			}
			position = sample.position
			advancingSince = now
			isStopped = false
			if !isPlaying {
				isPlaying = true
				return .resumed
			}
			return .progressed(jumped: hasJumped)
		case .buffering:
			position = estimatedPosition(at: now)
			advancingSince = nil
			isStopped = false
			return nil
		case .paused:
			let hasJumped = abs(sample.position - position) > Self.jumpTolerance
			if hasJumped, isSettling {
				return nil
			}
			position = sample.position
			advancingSince = nil
			isStopped = false
			if isPlaying {
				isPlaying = false
				return .paused
			}
			return hasJumped ? .progressed(jumped: true) : nil
		case .stopped:
			let end = estimatedPosition(at: now)
			let hasEnded = isNearEnd(at: now)
			isStopped = true
			advancingSince = nil
			guard isPlaying else { return nil }
			isPlaying = false
			if hasEnded {
				position = 0
				return .finished
			}
			position = end
			return .paused
		}
	}
	
	private mutating func observeSkip(to item: Item, transport: Transport, at now: ContinuousClock.Instant) -> SonosTransportEvent? {
		// Whenever a group stops, it goes back to the first track, which isn't a skip, and neither is playing on from there
		if item == .previous, transport == .stopped {
			let hasFinished = isPlaying && isNearEnd(at: now)
			let wasPlaying = isPlaying
			position = hasFinished ? 0 : estimatedPosition(at: now)
			isPlaying = false
			isStopped = true
			advancingSince = nil
			return hasFinished ? .finished : wasPlaying ? .paused : nil
		}
		if item == .previous, isStopped, !isPlaying, transport != .paused {
			isPlaying = true
			isStopped = false
			advancingSince = now
			return .resumed
		}
		let hasFinished = isPlaying && isNearEnd(at: now) && item == .next
		position = 0
		isPlaying = false
		isStopped = transport == .stopped
		advancingSince = nil
		if hasFinished {
			return .finished
		}
		let isPlaying = transport == .playing || transport == .buffering
		return item == .next ? .skippedToNext(isPlaying: isPlaying) : .skippedToPrevious(isPlaying: isPlaying)
	}
	
	private func isNearEnd(at now: ContinuousClock.Instant) -> Bool {
		duration > 0 && estimatedPosition(at: now) >= duration - Self.endTolerance
	}
	
	func estimatedPosition(at now: ContinuousClock.Instant) -> Double {
		guard let advancingSince else { return position }
		let estimate = position + (now - advancingSince) / .seconds(1)
		return duration > 0 ? min(estimate, duration) : estimate
	}
}
