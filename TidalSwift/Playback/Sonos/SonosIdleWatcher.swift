import Foundation
import OSLog

private let logger = Logger(category: "SonosIdleWatcher")

/// Notices the button being pressed on groups that don't play for the app, selected or not.
/// What was put on them elsewhere can also play or pause because of the app that put it there, so that only counts along with a touch.
final class SonosIdleWatcher {
	private static let pollInterval = Duration.seconds(1)
	
	/// The groups to watch right now
	var idleGroups: () -> [SonosGroupTarget] = { [] }
	/// Whether there is music that pausing a group moves there
	var isAppPlaying: () -> Bool = { false }
	/// Whether presses are left alone, as while learning a button
	var isPaused: () -> Bool = { false }
	/// Called with whether the group plays or pauses since, and whether that's a track of the app. Returns whether the app took over.
	var onPress: ((SonosGroupTarget, _ isPlaying: Bool, _ isOwnTrack: Bool) -> Bool)?
	/// Whether pausing a track of the app can start another one
	var replacesOwnTrack: () -> Bool = { false }
	/// Called regularly while a group still plays what the app left there in an earlier launch, which it has only a part of
	var onOrphan: ((SonosGroupTarget) -> Void)?
	/// The IDs of the groups whose button hands off
	var onReadyGroupsChange: ((Set<String>) -> Void)?
	
	private static let offerInterval = Duration.seconds(10)
	
	private let engine: SonosPlaybackEngine
	private let player: SonosPlayer
	private let events: SonosEvents
	/// The silent tracks that groups with an empty queue got, as their play button does nothing otherwise
	private var placeholders: [String: (url: URL, group: SonosGroupTarget)] = [:]
	private var lastOffers: [String: ContinuousClock.Instant] = [:]
	/// What a group has been doing since it last started or stopped playing
	private struct GroupState {
		let isPlaying: Bool
		var trackURI: String
		/// Whether it's at a placeholder, or what the app left there
		var isAtOwnTrack: Bool
		/// Whether it plays what the app left there in an earlier launch
		var isOrphan: Bool
		var lastSeen: Date
		/// From when this began, so that the touch that led to it isn't taken for a new one. `nil` if its speakers don't tell.
		let history: SonosButtonHistory?
	}
	
	private var states: [String: GroupState] = [:]
	private var readyGroupIDs: Set<String> = []
	/// Each group is asked on its own, so one that can't be reached doesn't hold up the others
	private var polledGroupIDs: Set<String> = []
	/// Groups that changed while they were asked, so the answer can be from before
	private var changedGroupIDs: Set<String> = []
	private var watchTask: Task<Void, Never>?
	
	init(engine: SonosPlaybackEngine, player: SonosPlayer, events: SonosEvents) {
		self.events = events
		self.engine = engine
		self.player = player
	}
	
	func start() {
		guard watchTask == nil else { return }
		watchTask = Task { [weak self] in
			while !Task.isCancelled {
				self?.pollGroups()
				try? await Task.sleep(for: Self.pollInterval)
			}
		}
	}
	
	func stop() {
		watchTask?.cancel()
		watchTask = nil
		events.follow([], for: .idleWatcher)
		states = [:]
		updateReadyGroups()
		for placeholder in placeholders.values {
			player.removePlaceholder(placeholder.url, on: placeholder.group)
		}
		placeholders = [:]
		lastOffers = [:]
	}
	
	private func pollGroups() {
		let groups = idleGroups()
		let ids = Set(groups.map(\.id))
		states = states.filter { ids.contains($0.key) }
		updateReadyGroups()
		events.follow(groups, for: .idleWatcher)
		groups.forEach(poll)
	}
	
	/// Asks the group right away
	func groupChanged(_ groupID: String) {
		guard watchTask != nil, let group = idleGroups().first(where: { $0.id == groupID }) else { return }
		if polledGroupIDs.contains(groupID) {
			changedGroupIDs.insert(groupID)
		} else {
			poll(group)
		}
	}
	
	private func poll(_ group: SonosGroupTarget) {
		if polledGroupIDs.insert(group.id).inserted {
			Task {
				defer {
					polledGroupIDs.remove(group.id)
					if changedGroupIDs.remove(group.id) != nil {
						groupChanged(group.id)
					}
				}
				let date = Date.now
				guard let snapshot = try? await engine.positionSnapshot(on: group), isWatching(group) else { return }
				let wasTakenOver = await observe(snapshot, of: group, at: date)
				if !wasTakenOver, needsPlaceholder(snapshot), isWatching(group) {
					await offerPlaceholder(on: group)
				}
				updateReadyGroups()
			}
		}
	}
	
	private func isWatching(_ group: SonosGroupTarget) -> Bool {
		watchTask != nil && idleGroups().contains { $0.id == group.id }
	}
	
	private func needsPlaceholder(_ snapshot: SonosPositionSnapshot) -> Bool {
		switch snapshot.transportState {
		case "STOPPED", "NO_MEDIA_PRESENT": snapshot.trackURI.isEmpty || engine.isDead(snapshot.trackURI)
		case "PAUSED_PLAYBACK": engine.isDead(snapshot.trackURI)
		default: false
		}
	}
	
	private func offerPlaceholder(on group: SonosGroupTarget) async {
		if let last = lastOffers[group.id], last > .now - Self.offerInterval { return }
		lastOffers[group.id] = .now
		states[group.id] = nil
		guard let url = await player.offerPlaceholder(on: group) else { return }
		if watchTask == nil {
			player.removePlaceholder(url, on: group)
		} else {
			placeholders[group.id] = (url, group)
			logger.info("Gave \(group.displayName) a placeholder to press play on")
		}
	}
	
	/// Returns whether the app took the group over
	private func observe(_ snapshot: SonosPositionSnapshot, of group: SonosGroupTarget, at date: Date) async -> Bool {
		let isPlaying: Bool
		switch snapshot.transportState {
		case "STOPPED", "PAUSED_PLAYBACK": isPlaying = false
		case "PLAYING", "TRANSITIONING": isPlaying = true
		default: return false
		}
		let uri = snapshot.trackURI
		let isAtOwnTrack = engine.isServing(uri)
		let isOrphan = isPlaying && engine.isDead(uri)
		if isOrphan, !isPaused() {
			onOrphan?(group)
		}
		if let state = states[group.id], state.isPlaying == isPlaying {
			states[group.id]?.trackURI = uri
			states[group.id]?.isAtOwnTrack = isAtOwnTrack
			states[group.id]?.isOrphan = isOrphan
			states[group.id]?.lastSeen = date
			// Left over from a press while it was paused
			if isPlaying, isAtPlaceholder(uri, of: group), !isPaused() {
				player.silence(group)
			}
			return false
		}
		
		let history = await SonosButtonHistory.load(for: group.rooms)
		guard isWatching(group) else { return false }
		let previous = states[group.id]
		states[group.id] = GroupState(isPlaying: isPlaying, trackURI: uri, isAtOwnTrack: isAtOwnTrack, isOrphan: isOrphan, lastSeen: date, history: history)
		guard let previous else { return false }
		let playsOwnTrack = isPlaying && previous.isAtOwnTrack && previous.trackURI == uri
		let wasTouched = previous.history.map { history?.hasTouch(after: $0, since: previous.lastSeen) == true } ?? false
		guard playsOwnTrack || wasTouched, !isPaused() else { return false }
		
		logger.info("\(isPlaying ? "Play" : "Pause", privacy: .public) was pressed on \(group.displayName), for a track of \(isAtOwnTrack ? "the app" : "something else", privacy: .public)")
		if onPress?(group, isPlaying, previous.isAtOwnTrack || previous.isOrphan) == true {
			states[group.id] = nil
			return true
		}
		if isPlaying, isAtPlaceholder(uri, of: group) {
			player.silence(group)
		}
		return false
	}
	
	private func isAtPlaceholder(_ uri: String, of group: SonosGroupTarget) -> Bool {
		placeholders[group.id].map { uri.contains($0.url.lastPathComponent) } ?? false
	}
	
	/// A group is ready while its play button starts the app's music, or its pause button moves it there
	private func updateReadyGroups() {
		let ids = Set(states.filter { _, state in
			if state.isPlaying {
				state.history != nil && (isAppPlaying() || state.isOrphan && replacesOwnTrack())
			} else {
				state.isAtOwnTrack || state.history != nil
			}
		}.keys)
		if ids != readyGroupIDs {
			readyGroupIDs = ids
			onReadyGroupsChange?(ids)
		}
	}
}
