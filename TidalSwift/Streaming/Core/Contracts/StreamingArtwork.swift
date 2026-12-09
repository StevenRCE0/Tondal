import Foundation

protocol StreamingArtwork: AnyObject {
	/// A URL of the image at least `size` pixels wide where the provider has one. Synchronous, as views call it while rendering.
	func artworkURL(for artwork: MediaArtwork, size: Int) -> URL?
}

extension StreamingArtwork {
	/// Covers ``MediaArtwork/url(_:)`` and ``MediaArtwork/variants(_:)``. Providers that issue ``MediaArtwork/providerToken(_:)`` implement their own.
	func artworkURL(for artwork: MediaArtwork, size: Int) -> URL? {
		artwork.bestURL(for: size)
	}
}
