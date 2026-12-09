import Foundation
import TidalSwiftLib

/// The reference ``StreamingService``, built on TidalSwiftLib's `Session`
final class TidalStreamingService: StreamingService {
	/// For code that still uses TidalSwiftLib directly. New code goes through the ``StreamingService`` requirements.
	let session: Session
	var pendingWebLogin: PKCEAuthorization?
	
	let descriptor = StreamingProviderDescriptor(
		id: .tidal,
		displayName: "Tidal",
		capabilities: [.favorites, .playlistEditing, .videos, .mixes, .newReleases, .radio, .lyrics, .credits, .artistBios, .spatialAudio, .downloads],
		qualities: AudioQualityTier.allCases,
		loginMethods: [.deviceCode, .webRedirect]
	)
	
	init(session: Session) {
		self.session = session
	}
	
	convenience init(keychainService: String) {
		self.init(session: Session(config: nil, keychainService: keychainService))
	}
	
	func intValue(of id: MediaID, kind: MediaKind) throws -> Int {
		guard let value = Int(try ownValue(of: id, kind: kind)) else {
			throw StreamingServiceError.foreignID(id)
		}
		return value
	}
	
	func favorites() throws -> Favorites {
		guard let favorites = session.favorites else {
			throw StreamingServiceError.notLoggedIn
		}
		return favorites
	}
}
