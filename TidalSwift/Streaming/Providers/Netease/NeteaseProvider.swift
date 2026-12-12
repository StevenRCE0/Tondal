import Foundation

struct NeteaseProvider: StreamingProvider {
	var descriptor: StreamingProviderDescriptor {
		NeteaseStreamingService.descriptor
	}

	func makeService(credentials: AccountCredentials) -> any StreamingService {
		NeteaseStreamingService(credentials: credentials)
	}
}
