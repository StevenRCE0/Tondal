import Foundation
import TidalSwiftLib

extension StreamingServiceRegistry {
	var tidal: TidalStreamingService {
		guard let tidal = service(for: .tidal) as? TidalStreamingService else {
			preconditionFailure("makeDefault(keychainService:) always registers Tidal")
		}
		return tidal
	}
}
