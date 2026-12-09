import Foundation

nonisolated enum MediaKind: String, Codable, Sendable, CaseIterable {
	case artist
	case album
	case track
	case video
	case playlist
	case mix
}

/// Identifies one item of one provider. `value` is opaque to everyone but the provider that issued it.
nonisolated struct MediaID: Hashable, Codable, Sendable, CustomStringConvertible {
	let provider: StreamingProviderID
	let kind: MediaKind
	let value: String
	
	init(provider: StreamingProviderID, kind: MediaKind, value: String) {
		self.provider = provider
		self.kind = kind
		self.value = value
	}
	
	var description: String {
		"\(provider.rawValue):\(kind.rawValue):\(value)"
	}
}
