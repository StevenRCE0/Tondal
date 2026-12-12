import Foundation
import Observation

/// The streaming services of one account's window, and which one is active. So far that's the account's own service.
/// Read it with `@Environment(StreamingServiceRegistry.self)`.
@Observable
final class StreamingServiceRegistry {
	private(set) var services: [any StreamingService] = []
	
	init(services: [any StreamingService] = []) {
		for service in services {
			register(service)
		}
	}
	/// Falls back to the first registered service while unset or unknown
	var activeProviderID: StreamingProviderID?
	
	var active: (any StreamingService)? {
		activeProviderID.flatMap(service(for:)) ?? services.first
	}
	
	/// Adds a service, replacing one with the same provider ID
	func register(_ service: any StreamingService) {
		if let index = services.firstIndex(where: { $0.providerID == service.providerID }) {
			services[index] = service
		} else {
			services.append(service)
		}
	}
	
	func service(for providerID: StreamingProviderID) -> (any StreamingService)? {
		services.first { $0.providerID == providerID }
	}
	
	/// The service that issued an ID, which works across providers, e.g. for a queue that mixes them
	func service(owning id: MediaID) -> (any StreamingService)? {
		service(for: id.provider)
	}
}
