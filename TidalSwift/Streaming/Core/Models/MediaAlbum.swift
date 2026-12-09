import Foundation

nonisolated enum MediaAlbumKind: String, Codable, Sendable {
	case album
	case ep
	case single
	case compilation
	case unknown
}

/// An album as far as the provider returned it. Lists often hold partial albums: load the full one with ``StreamingCatalog/album(_:)``.
nonisolated struct MediaAlbum: Identifiable, Hashable, Codable, Sendable {
	let id: MediaID
	var title: String
	var version: String?
	var kind: MediaAlbumKind = .unknown
	var artists: [MediaArtist] = []
	var artwork: MediaArtwork?
	var releaseDate: Date?
	var trackCount: Int?
	var discCount: Int?
	var duration: TimeInterval?
	var isExplicit = false
	var bestQuality: AudioQualityTier?
	var hasSpatialAudio = false
	var copyright: String?
	var webURL: URL?
}
