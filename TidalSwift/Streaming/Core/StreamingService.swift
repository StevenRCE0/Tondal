import Foundation

/// Everything the app needs from a music streaming provider.
///
/// To add a provider, implement this protocol in `Streaming/Providers/<Name>/` with a ``StreamingProvider`` that makes it per account, registered in ``StreamingProviders/all``.
/// The requirements grouped under an optional ``StreamingCapabilities`` member have defaults that throw ``StreamingServiceError/unsupported(_:)``:
/// leave out what the provider lacks and its descriptor doesn't claim. See `docs/streaming-services.md`.
/// Services are main-actor classes, so they can be handed to concurrent loads.
protocol StreamingService: StreamingAuthentication, StreamingCatalog, StreamingLibrary, StreamingPlaylistEditing, StreamingPlayback, StreamingArtwork, Sendable {
	var descriptor: StreamingProviderDescriptor { get }
}

extension StreamingService {
	var providerID: StreamingProviderID {
		descriptor.id
	}
	
	func supports(_ capabilities: StreamingCapabilities) -> Bool {
		descriptor.capabilities.isSuperset(of: capabilities)
	}
	
	func owns(_ id: MediaID) -> Bool {
		id.provider == providerID
	}
	
	/// The provider's own value of an ID this service issued, for implementations to call before they use it
	func ownValue(of id: MediaID, kind: MediaKind) throws -> String {
		guard owns(id), id.kind == kind else {
			throw StreamingServiceError.foreignID(id)
		}
		return id.value
	}
	
	func mediaID(_ kind: MediaKind, _ value: String) -> MediaID {
		MediaID(provider: providerID, kind: kind, value: value)
	}
}
