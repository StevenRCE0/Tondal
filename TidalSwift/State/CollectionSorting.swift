import Foundation

/// How a library collection is ordered. Saved by name; states saved before that hold a ``LegacySorting``.
nonisolated protocol CollectionSorting: RawRepresentable, Hashable, Codable where RawValue == String {
	associatedtype LegacySorting: Decodable
	
	static var random: Self { get }
	
	init(_ sorting: LegacySorting)
}

nonisolated extension CollectionSorting {
	/// Whether ascending and descending differ in meaning
	var isDirectional: Bool {
		self != .random
	}
	
	init(from decoder: any Decoder) throws {
		let container = try decoder.singleValueContainer()
		if let name = try? container.decode(String.self), let sorting = Self(rawValue: name) {
			self = sorting
		} else {
			self.init(try container.decode(LegacySorting.self))
		}
	}
}

nonisolated enum MediaAlbumSorting: String, CollectionSorting {
	case dateAdded
	case title
	case artists
	case releaseDate
	case duration
	case popularity
	case random
}

nonisolated enum MediaArtistSorting: String, CollectionSorting {
	case dateAdded
	case name
	case popularity
	case random
}

nonisolated enum MediaTrackSorting: String, CollectionSorting {
	case dateAdded
	case title
	case artists
	case album
	case duration
	case popularity
	case albumReleaseDate
	case random
}

nonisolated enum MediaVideoSorting: String, CollectionSorting {
	case dateAdded
	case title
	case artists
	case releaseDate
	case duration
	case popularity
	case random
}

nonisolated enum MediaPlaylistSorting: String, CollectionSorting {
	case dateAdded
	case title
	case lastUpdated
	case created
	case numberOfTracks
	case duration
	case type
	case popularity
	case creator
	case random
}
