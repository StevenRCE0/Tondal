import Foundation

/// Stable identifier of a streaming provider, such as `tidal`. It is persisted, so never rename an existing one.
nonisolated struct StreamingProviderID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
	let rawValue: String
	
	init(rawValue: String) {
		self.rawValue = rawValue
	}
	
	init(stringLiteral value: String) {
		self.init(rawValue: value)
	}
	
	var description: String {
		rawValue
	}
}
