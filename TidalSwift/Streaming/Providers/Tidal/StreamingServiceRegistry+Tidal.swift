import Foundation
import TidalSwiftLib

extension StreamingServiceRegistry {
	var tidal: TidalStreamingService {
		guard let tidal = service(for: .tidal) as? TidalStreamingService else {
			preconditionFailure("Every account is a Tidal account so far")
		}
		return tidal
	}
}
