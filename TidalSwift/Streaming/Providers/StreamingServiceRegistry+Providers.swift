import Foundation

extension StreamingServiceRegistry {
	/// Every provider the app ships with. Register a new one here.
	static func makeDefault(keychainService: String) -> StreamingServiceRegistry {
		let registry = StreamingServiceRegistry()
		registry.register(TidalStreamingService(keychainService: keychainService))
		return registry
	}
}
