import Foundation
import Network
import Observation

/// Whether the Mac has a usable network path, so views can tell being offline apart from content that's gone
@Observable
final class NetworkStatus {
	static let shared = NetworkStatus()

	private(set) var isConnected = true

	@ObservationIgnored private let monitor = NWPathMonitor()

	private init() {
		monitor.pathUpdateHandler = { [weak self] path in
			let isConnected = path.status == .satisfied
			MainActor.assumeIsolated {
				guard let self, self.isConnected != isConnected else { return }
				self.isConnected = isConnected
			}
		}
		monitor.start(queue: .main)
	}
}
