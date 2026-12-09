import Foundation

nonisolated struct MediaAccount: Identifiable, Hashable, Codable, Sendable {
	let id: String
	var displayName: String
	var email: String?
	var countryCode: String?
	var artwork: MediaArtwork?
	/// The plan as the provider names it, e.g. "HiFi Plus"
	var subscription: String?
	var bestQuality: AudioQualityTier?
}
