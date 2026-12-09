import Foundation

/// A generated, personalized playlist, like a daily mix
nonisolated struct MediaMix: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var title: String
	var subtitle: String?
	var artwork: MediaArtwork?
}
