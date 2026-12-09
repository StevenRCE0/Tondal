import Foundation

/// The people who had one role on a track or album, like all its producers
nonisolated struct MediaCredit: Hashable, Codable, Sendable {
	var role: String
	var contributors: [MediaContributor]
}

nonisolated struct MediaContributor: Hashable, Codable, Sendable {
	var name: String
	/// Set if the contributor is an artist the provider has a page for
	var artistID: MediaID?
}
