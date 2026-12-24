import Foundation
import Observation
import OSLog

private let logger = Logger(category: "SonosButtonLearner")

/// Learns how a speaker's light flashes for its play button, from the user pressing it twice
@Observable
final class SonosButtonLearner {
	enum State: Equatable {
		case waitingForFirstPress
		case waitingForSecondPress
		case learned
		/// The speaker doesn't tell what its light does
		case unsupported
		case timedOut
	}
	
	private static let timeout = Duration.seconds(60)
	
	private(set) var state = State.waitingForFirstPress
	/// The button does nothing else meanwhile
	private(set) var isLearning = false
	@ObservationIgnored private var learnTask: Task<Void, Never>?
	
	func start(with group: SonosGroupTarget) {
		learnTask?.cancel()
		state = .waitingForFirstPress
		isLearning = true
		learnTask = Task {
			let result = await learn(from: group)
			guard !Task.isCancelled else { return }
			state = result
			isLearning = false
		}
	}
	
	func cancel() {
		learnTask?.cancel()
		learnTask = nil
		isLearning = false
	}
	
	private func learn(from group: SonosGroupTarget) async -> State {
		var starts: [String: Date] = [:]
		for room in group.rooms {
			if let entries = await SonosLightEntry.load(from: room) {
				starts[room.id] = entries.last?.date ?? .distantPast
			}
		}
		guard !starts.isEmpty else { return .unsupported }
		
		let end = ContinuousClock.now + Self.timeout
		while !Task.isCancelled, .now < end {
			try? await Task.sleep(for: .milliseconds(250))
			for room in group.rooms {
				guard let start = starts[room.id], let entries = await SonosLightEntry.load(from: room), !Task.isCancelled else { continue }
				let flashes = Self.flashes(in: entries).filter { $0.date > start }.map(\.pattern)
				if let touch = flashes.first(where: { flash in flashes.count { $0 == flash } >= 2 }) {
					SonosLightPattern.learnedTouches[room.id] = touch
					logger.info("Learned the button of \(room.name): \(String(describing: touch.steps), privacy: .public)")
					return .learned
				}
				if !flashes.isEmpty {
					state = .waitingForSecondPress
				}
			}
		}
		return .timedOut
	}
	
	/// The short changes of a resting light, which is how it answers a touch. What it does right after one, as playback changes, isn't one,
	/// and neither is how it adapts to the room's brightness, as it rests like that before or after.
	nonisolated static func flashes(in entries: [SonosLightEntry]) -> [SonosLightEntry] {
		func duration(_ index: Int) -> TimeInterval {
			guard index + 1 < entries.count else { return .infinity }
			return entries[index + 1].date.timeIntervalSince(entries[index].date)
		}
		let resting = Set(entries.indices.filter { duration($0) >= 2 }.map { entries[$0].pattern })
		// Nothing is known of what was before the first one
		return entries.indices.dropFirst()
			.filter { duration($0 - 1) >= 0.5 && !resting.contains(entries[$0].pattern) }
			.map { entries[$0] }
	}
}
