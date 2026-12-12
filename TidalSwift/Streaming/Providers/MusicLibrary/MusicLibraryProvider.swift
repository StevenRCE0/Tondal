#if os(macOS)
import Foundation

struct MusicLibraryProvider: StreamingProvider {
	var descriptor: StreamingProviderDescriptor {
		MusicLibraryStreamingService.descriptor
	}

	func makeService(credentials: AccountCredentials) -> any StreamingService {
		MusicLibraryStreamingService(credentials: credentials)
	}
}
#endif
