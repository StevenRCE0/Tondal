import Foundation
import OSLog

private let logger = Logger(category: "SonosEvents")

/// Has speakers tell when their playback changes, so that the app doesn't only notice with its next regular check.
/// SonosKit has no events, and they can get lost or blocked by a firewall, so they only bring that check forward.
final class SonosEvents {
	enum Follower {
		case idleWatcher, player
	}
	
	private static let renewInterval = Duration.seconds(120)
	private static let retryInterval = Duration.seconds(30)
	
	/// Called with the ID of the group whose playback changed
	var onChange: ((String) -> Void)?
	
	private let engine: SonosPlaybackEngine
	private var followedGroups: [Follower: [SonosGroupTarget]] = [:]
	private var subscriptions: [String: (ip: String, task: Task<Void, Never>)] = [:]
	
	init(engine: SonosPlaybackEngine) {
		self.engine = engine
		engine.setEventHandler { [weak self] groupID in
			Task { @MainActor in self?.onChange?(groupID) }
		}
	}
	
	func follow(_ groups: [SonosGroupTarget], for follower: Follower) {
		followedGroups[follower] = groups
		let ips = Dictionary(followedGroups.values.joined().map { ($0.id, $0.coordinatorIP) }, uniquingKeysWith: { first, _ in first })
		for (id, subscription) in subscriptions where ips[id] != subscription.ip {
			subscription.task.cancel()
			subscriptions[id] = nil
		}
		for (id, ip) in ips where subscriptions[id] == nil {
			subscriptions[id] = (ip, Task { [engine] in await Self.stayingSubscribed(to: id, at: ip, engine: engine) })
		}
	}
	
	private static func stayingSubscribed(to groupID: String, at ip: String, engine: SonosPlaybackEngine) async {
		var subscriptionID: String?
		while !Task.isCancelled {
			let isRenewal = subscriptionID != nil
			do {
				subscriptionID = try await engine.subscribe(to: groupID, at: ip, renewing: subscriptionID)
			} catch {
				subscriptionID = nil
				// The speaker forgot about it, like after a restart
				if isRenewal { continue }
				logger.info("No events from \(ip): \(error.localizedDescription, privacy: .public)")
			}
			try? await Task.sleep(for: subscriptionID == nil ? retryInterval : renewInterval)
		}
		if let subscriptionID {
			Task { await engine.unsubscribe(subscriptionID, at: ip) }
		}
	}
}
