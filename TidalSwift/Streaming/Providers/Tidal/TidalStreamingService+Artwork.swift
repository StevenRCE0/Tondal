import Foundation
import TidalSwiftLib

extension TidalStreamingService {
	func artworkURL(for artwork: MediaArtwork, size: Int) -> URL? {
		artwork.tidalImageURL(session: session, size: size)
	}
}
