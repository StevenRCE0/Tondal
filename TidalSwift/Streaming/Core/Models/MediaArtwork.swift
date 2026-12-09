import Foundation

/// An image as the provider describes it. Resolve it to a URL with ``StreamingArtwork/artworkURL(for:size:)``.
nonisolated enum MediaArtwork: Hashable, Codable, Sendable {
	/// One image that fits every size
	case url(URL)
	/// The same image in several widths
	case variants([MediaArtworkVariant])
	/// A provider-specific key that only its service turns into a URL, e.g. one that builds sized URLs on demand
	case providerToken(String)
	
	/// The URL for `url` and `variants`: the smallest variant at least `size` pixels wide, or the largest there is
	func bestURL(for size: Int) -> URL? {
		switch self {
		case let .url(url):
			url
		case let .variants(variants):
			(variants.sorted { $0.width < $1.width }.first { $0.width >= size } ?? variants.max { $0.width < $1.width })?.url
		case .providerToken:
			nil
		}
	}
}

nonisolated struct MediaArtworkVariant: Hashable, Codable, Sendable {
	let width: Int
	let url: URL
}
