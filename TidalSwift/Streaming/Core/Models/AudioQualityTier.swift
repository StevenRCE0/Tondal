import Foundation

/// Provider-neutral audio quality, ordered from worst to best
nonisolated enum AudioQualityTier: Int, Codable, Sendable, CaseIterable, Comparable, Identifiable {
	/// Around 96 kbps
	case lossyLow
	/// Around 320 kbps
	case lossyHigh
	/// CD quality, 16 bit / 44.1 kHz
	case lossless
	/// Up to 24 bit / 192 kHz
	case hiResLossless
	
	var id: Self {
		self
	}
	
	static func < (lhs: AudioQualityTier, rhs: AudioQualityTier) -> Bool {
		lhs.rawValue < rhs.rawValue
	}
}
