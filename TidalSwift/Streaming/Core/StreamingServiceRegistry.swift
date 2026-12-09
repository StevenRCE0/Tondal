import Foundation
import Observation

/// Owns the streaming services the app knows and which one is active.
/// Read it with `@Environment(StreamingServiceRegistry.self)`.
@Observable
final class StreamingServiceRegistry {
	private(set) var services: [any StreamingService] = []
	/// Falls back to the first registered service while unset or unknown
	var activeProviderID: StreamingProviderID?
	
	var active: (any StreamingService)? {
		activeProviderID.flatMap(service(for:)) ?? services.first
	}
	
	var descriptors: [StreamingProviderDescriptor] {
		services.map(\.descriptor)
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
