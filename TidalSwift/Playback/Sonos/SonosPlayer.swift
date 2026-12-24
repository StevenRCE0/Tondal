import Foundation
import OSLog

private let logger = Logger(category: "SonosPlayer")

/// Plays on the group selected in `SonosManager`, whose Sonos app and speaker buttons control the player in turn
final class SonosPlayer {
	/// Also asked in between, whenever the group tells that something changed
	private static let pollInterval = Duration.seconds(1)
	
	var onEvent: ((SonosPlayerEvent) -> Void)?
	var onCommand: ((ExternalCommand) -> Void)?
	/// Called after the command to play or pause, if it came from a button on the speakers and not from an app
	var onButtonPress: (() -> Void)?
	private var buttonHistory: SonosButtonHistory?
	private var lastPoll = Date.now
	/// The speakers already did what the command says, so the player carrying it out doesn't go back to them.
	/// Not set for skips, after which the player can want something else, like pausing after the track.
	private var isSendingCommand = false
	
	private let manager: SonosManager
	private let engine: SonosPlaybackEngine
	private let events: SonosEvents
	/// The group that has the item, which stays the same when another one gets selected
	private var group: SonosGroupTarget?
	private var item: SonosItem?
	private var streamURL: URL?
	/// The item's number in the group's queue
	private var trackNumber = 1
	private var neighbors = SonosNeighbors()
	/// What the group's queue has, which can lag behind
	private var sentNeighbors = SonosNeighbors()
	private var previousURL: URL?
	private var nextURL: URL?
	/// Set while the group is at a neighbor, and the app isn't yet
	private var skip: Skip?
	private var tracker = SonosTransportTracker()
	
	private struct Skip {
		let isForward: Bool
		let isPlaying: Bool
		let isStopped: Bool
	}
	
	private var loadID = 0
	private var commandID = 0
	private var pendingCommands = 0
	private var commandTask: Task<Void, Never>?
	private var pollTask: Task<Void, Never>?
	private var pollID = 0
	
	init(manager: SonosManager, engine: SonosPlaybackEngine, events: SonosEvents) {
		self.events = events
		self.manager = manager
		self.engine = engine
	}
	
	/// Whether the item was played since it was loaded
	private(set) var wasPlayed = false
	/// Whether the group has an item of the app, or a neighbor after a skip
	var hasItem: Bool { group != nil }
	/// Whether the group is still at the item. The position outlives it, to resume from.
	var isLoaded: Bool { group != nil && skip == nil }
	/// Goes on between the times the group is asked
	var position: Double { tracker.estimatedPosition(at: .now) }
	var duration: Double { tracker.duration }
	var status: String {
		get { manager.transportStatus }
		set { manager.transportStatus = newValue }
	}
	
	/// Follows the group's item from now on
	func activate() {
		pollTask?.cancel()
		events.follow(manager.activeGroup.map { [$0] } ?? [], for: .player)
		pollTask = Task { [weak self] in
			while !Task.isCancelled {
				try? await Task.sleep(for: Self.pollInterval)
				guard !Task.isCancelled, let self else { return }
				await poll()
			}
		}
	}
	
	func deactivate() {
		pollTask?.cancel()
		pollTask = nil
		events.follow([], for: .player)
		unload()
	}
	
	/// Asks the group right away
	func groupChanged(_ groupID: String) {
		guard pollTask != nil, groupID == group?.id else { return }
		Task { await poll() }
	}
	
	/// Hands the item to the group without playing it. Throws `CancellationError` if it was unloaded or replaced meanwhile.
	func load(_ item: SonosItem, startAt seconds: Double) async throws {
		unload()
		guard let target = manager.activeGroup else { throw CancellationError() }
		let id = loadID
		tracker = SonosTransportTracker(position: seconds, duration: item.duration)
		status = "Buffering…"
		
		let result: Result<URL, any Error> = await withCheckedContinuation { continuation in
			send { [engine] in
				do {
					continuation.resume(returning: .success(try await engine.load(item, on: target)))
				} catch {
					continuation.resume(returning: .failure(error))
				}
			}
		}
		guard id == loadID else { throw CancellationError() }
		streamURL = try result.get()
		self.item = item
		group = target
		tracker.settle(at: .now)
		status = "Paused"
		lastPoll = .now
		Task {
			let history = await SonosButtonHistory.load(for: target.rooms)
			if id == loadID {
				buttonHistory = history
			}
		}
	}
	
	func play() {
		guard !isSendingCommand, isLoaded, let group else { return }
		let wasStopped = tracker.isStopped
		let resumePosition = wasStopped ? tracker.position : 0
		tracker.play(at: .now)
		wasPlayed = true
		status = "Playing"
		let id = loadID
		send(settles: true) { [weak self, engine] in
			do {
				// A group that got to the end of its queue is at the first track
				if wasStopped, let trackNumber = self?.trackNumber {
					try? await engine.seek(toTrack: trackNumber, on: group)
				}
				try await engine.play(on: group)
			} catch {
				logger.error("Sonos play failed: \(error.localizedDescription, privacy: .public)")
				guard let self, id == loadID else { return }
				tracker.playFailed()
				status = "Error: \(error.localizedDescription)"
				onEvent?(.failed)
				return
			}
			// A stopped speaker starts over, and only seeks once it plays
			if resumePosition > 1 {
				await Self.seek(to: resumePosition, on: group, engine: engine, attempts: 4)
			}
		}
	}
	
	func pause() {
		guard !isSendingCommand, isLoaded, let group else { return }
		tracker.pause(at: .now)
		status = "Paused"
		guard !tracker.isStopped else { return }
		send(settles: true) { [engine] in
			do {
				try await engine.pause(on: group)
			} catch {
				logger.error("Sonos pause failed: \(error.localizedDescription, privacy: .public)")
			}
		}
	}
	
	func seek(to seconds: Double) {
		guard !isSendingCommand, isLoaded, let group else { return }
		tracker.seek(to: seconds, at: .now)
		// A stopped speaker can't seek, so playing restores the position
		guard !tracker.isStopped else { return }
		send(settles: true) { [engine] in
			await Self.seek(to: seconds, on: group, engine: engine, attempts: 1)
		}
	}
	
	/// Puts the tracks around the item in the group's queue, which lets the Sonos app and the speakers skip to them
	func setNeighbors(_ neighbors: SonosNeighbors) {
		self.neighbors = neighbors
		sendNeighbors()
	}
	
	private func sendNeighbors() {
		guard isLoaded, let group, let streamURL, neighbors != sentNeighbors else { return }
		let id = loadID
		send { [weak self, engine] in
			do {
				// Each side on its own, so the group keeps what it has buffered of the other
				if let self, id == loadID, neighbors.next != sentNeighbors.next {
					let next = neighbors.next
					// Skipped meanwhile, which the next poll notices, or not there yet, after which it tries again
					guard let result = try await engine.setNext(next, after: streamURL, keepsPrevious: sentNeighbors.previous != nil, on: group),
						  id == loadID else { return }
					sentNeighbors.next = next
					nextURL = result.url
					trackNumber = result.trackNumber
				}
				if let self, id == loadID, neighbors.previous != sentNeighbors.previous {
					let previous = neighbors.previous
					guard let result = try await engine.setPrevious(previous, before: streamURL, on: group), id == loadID else { return }
					sentNeighbors.previous = previous
					previousURL = result.url
					trackNumber = result.trackNumber
				}
			} catch {
				logger.error("Sonos queue update failed: \(error.localizedDescription, privacy: .public)")
			}
		}
	}
	
	/// Goes on with the neighbor the group skipped to, without loading it again. Returns false if the group isn't at that track.
	func adoptSkip(to trackID: MediaID) -> Bool {
		guard let skip, let url = skip.isForward ? nextURL : previousURL,
			  let newItem = skip.isForward ? sentNeighbors.next : sentNeighbors.previous,
			  newItem.trackID == trackID else { return false }
		loadID += 1
		sentNeighbors = skip.isForward ? SonosNeighbors(previous: item) : SonosNeighbors(next: item)
		previousURL = skip.isForward ? streamURL : nil
		nextURL = skip.isForward ? nil : streamURL
		trackNumber += skip.isForward ? 1 : -1
		neighbors = sentNeighbors
		item = newItem
		streamURL = url
		tracker = SonosTransportTracker(duration: newItem.duration)
		tracker.adopt(isPlaying: skip.isPlaying, isStopped: skip.isStopped, at: .now)
		status = skip.isPlaying ? "Playing" : "Paused"
		self.skip = nil
		logger.info("Followed the group to \(newItem.metadata.title)")
		return true
	}
	
	/// Stops the item, unless the group plays something else by now
	func unload() {
		loadID += 1
		let ownURLs = [streamURL, previousURL, nextURL].compactMap(\.self)
		if let group, !tracker.isStopped {
			send { [engine] in
				// Never stop what someone else started since the last poll
				guard let snapshot = try? await engine.positionSnapshot(on: group),
					  snapshot.trackURI.isEmpty || ownURLs.contains(where: { Self.isAt($0, in: snapshot) }) else { return }
				try? await engine.stop(on: group)
			}
		}
		forgetItem()
		tracker = SonosTransportTracker()
		status = "Idle"
	}
	
	private func forgetItem() {
		group = nil
		item = nil
		streamURL = nil
		trackNumber = 1
		neighbors = SonosNeighbors()
		sentNeighbors = SonosNeighbors()
		previousURL = nil
		nextURL = nil
		skip = nil
		wasPlayed = false
		buttonHistory = nil
	}
	
	private static func seek(to seconds: Double, on group: SonosGroupTarget, engine: SonosPlaybackEngine, attempts: Int) async {
		for attempt in 1...attempts {
			do {
				try await engine.seek(to: seconds, on: group)
				return
			} catch {
				if attempt == attempts {
					logger.error("Sonos seek failed: \(error.localizedDescription, privacy: .public)")
				} else {
					try? await Task.sleep(for: .milliseconds(300))
				}
			}
		}
	}
	
	/// Runs commands one after another, so quick ones can't overtake each other
	/// - Parameter settles: The command changes the state, which a slow group only starts to do once it answers
	private func send(settles: Bool = false, _ command: @escaping () async -> Void) {
		commandID += 1
		pendingCommands += 1
		let id = loadID
		let previous = commandTask
		commandTask = Task {
			await previous?.value
			await command()
			pendingCommands -= 1
			if settles, id == loadID {
				tracker.settle(at: .now)
			}
		}
	}
	
	/// Stops whatever a group plays, to make way for the app. Called before anything else is sent, as the rest takes longer.
	func silence(_ group: SonosGroupTarget) {
		send { [engine] in
			try? await engine.stop(on: group)
		}
	}
	
	/// Gives a group with an empty queue a silent track to press play on. In line with the other commands, so it never gets between those of a load.
	func offerPlaceholder(on group: SonosGroupTarget) async -> URL? {
		await withCheckedContinuation { continuation in
			send { [weak self, engine] in
				guard self?.group?.id != group.id else {
					continuation.resume(returning: nil)
					return
				}
				do {
					continuation.resume(returning: try await engine.offerPlaceholder(on: group))
				} catch {
					logger.error("Couldn't give \(group.displayName) a placeholder: \(error.localizedDescription, privacy: .public)")
					continuation.resume(returning: nil)
				}
			}
		}
	}
	
	func removePlaceholder(_ url: URL, on group: SonosGroupTarget) {
		send { [engine] in
			try? await engine.removePlaceholder(url, on: group)
		}
	}
	
	private func poll() async {
		guard pendingCommands == 0, isLoaded, let group else { return }
		let id = commandID
		pollID += 1
		let currentPollID = pollID
		let date = Date.now
		guard let snapshot = try? await engine.positionSnapshot(on: group),
			  currentPollID == pollID, !Task.isCancelled, id == commandID, group.id == self.group?.id else { return }
		let previousPoll = lastPoll
		lastPoll = date
		
		let item = self.item(in: snapshot)
		let wasPlaying = tracker.isPlaying
		let event = tracker.observe(SonosTransportTracker.Sample(
			item: item,
			transport: Self.transport(snapshot.transportState),
			position: snapshot.relTime,
			duration: snapshot.duration
		), at: .now)
		
		if event == .takenOver {
			logger.info("\(group.displayName) plays something else now")
			loadID += 1
			forgetItem()
			status = "In use by another app"
		} else if snapshot.transportState == "TRANSITIONING" {
			status = "Buffering…"
		} else {
			status = tracker.isPlaying ? "Playing" : "Paused"
		}
		if item == .current {
			sendNeighbors()
		}
		if let event {
			handle(event, at: item, wasPlaying: wasPlaying)
			if event == .paused || event == .resumed {
				checkButton(since: previousPoll)
			}
		}
	}
	
	private func checkButton(since date: Date) {
		guard let group else { return }
		let id = loadID
		Task {
			let history = await SonosButtonHistory.load(for: group.rooms)
			guard id == loadID else { return }
			let previous = buttonHistory
			buttonHistory = history
			if let previous, history?.hasTouch(after: previous, since: date) == true {
				onButtonPress?()
			}
		}
	}
	
	private func handle(_ event: SonosTransportEvent, at item: SonosTransportTracker.Item, wasPlaying: Bool) {
		let id = loadID
		switch event {
		case .resumed:
			sendCommand(.play)
			wasPlayed = hasItem
			if item != .current {
				returnToItem()
			}
			onEvent?(.progressed)
		case .paused:
			sendCommand(.pause)
			onEvent?(.progressed)
		case .progressed(jumped: true):
			sendCommand(.seek(to: tracker.position))
		case .progressed(jumped: false):
			onEvent?(.progressed)
		case .skippedToNext(let isPlaying), .skippedToPrevious(let isPlaying):
			// Before the skip, so that the next track loads the way the speakers are now
			if isPlaying != wasPlaying {
				sendCommand(isPlaying ? .play : .pause)
			}
			skip = Skip(isForward: item == .next, isPlaying: isPlaying, isStopped: tracker.isStopped)
			sendCommand(item == .next ? .next : .previous)
		case .finished:
			if item == .next {
				skip = Skip(isForward: true, isPlaying: true, isStopped: false)
			}
			onEvent?(.finished)
		case .takenOver:
			onEvent?(.takenOver)
		}
		// The player stayed at the track, like when it's repeated
		if skip != nil, id == loadID {
			onEvent?(.leftItem)
		}
	}
	
	/// Stopping took the group back to the first track, from which it was resumed
	private func returnToItem() {
		guard let group else { return }
		let position = tracker.position
		send(settles: true) { [trackNumber, engine] in
			try? await engine.seek(toTrack: trackNumber, on: group)
			try? await engine.play(on: group)
			if position > 1 {
				await Self.seek(to: position, on: group, engine: engine, attempts: 4)
			}
		}
	}
	
	private func sendCommand(_ command: ExternalCommand) {
		isSendingCommand = command != .next && command != .previous
		onCommand?(command)
		isSendingCommand = false
	}
	
	private static func transport(_ state: String) -> SonosTransportTracker.Transport? {
		switch state {
		case "PLAYING": .playing
		case "TRANSITIONING": .buffering
		case "PAUSED_PLAYBACK": .paused
		case "STOPPED": .stopped
		default: nil
		}
	}
	
	private func item(in snapshot: SonosPositionSnapshot) -> SonosTransportTracker.Item {
		// Some states report no URI, which doesn't mean that the item is gone
		if snapshot.trackURI.isEmpty || Self.isAt(streamURL, in: snapshot) { return .current }
		if Self.isAt(nextURL, in: snapshot) { return .next }
		if Self.isAt(previousURL, in: snapshot) { return .previous }
		return .foreign
	}
	
	private static func isAt(_ url: URL?, in snapshot: SonosPositionSnapshot) -> Bool {
		guard let url else { return false }
		return snapshot.trackURI.contains(url.lastPathComponent)
	}
}
