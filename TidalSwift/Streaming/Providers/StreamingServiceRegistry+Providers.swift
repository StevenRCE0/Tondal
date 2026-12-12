import Foundation

enum StreamingProviders {
	/// Every provider the app ships with. Register a new one here.
	static let all: [any StreamingProvider] = {
		var providers: [any StreamingProvider] = [TidalProvider(), NeteaseProvider()]
		#if os(macOS)
		providers.append(MusicLibraryProvider())
		#endif
		return providers
	}()
	
	static func provider(for id: StreamingProviderID) -> (any StreamingProvider)? {
		all.first { $0.id == id }
	}
}
