import TidalSwiftLib

nonisolated extension MediaAlbumSorting {
	init(_ sorting: AlbumSorting) {
		switch sorting {
		case .dateAdded: self = .dateAdded
		case .title: self = .title
		case .artists: self = .artists
		case .releaseDate: self = .releaseDate
		case .duration: self = .duration
		case .popularity: self = .popularity
		}
	}
}

nonisolated extension MediaArtistSorting {
	init(_ sorting: ArtistSorting) {
		switch sorting {
		case .dateAdded: self = .dateAdded
		case .name: self = .name
		case .popularity: self = .popularity
		}
	}
}

nonisolated extension MediaTrackSorting {
	init(_ sorting: TrackSorting) {
		switch sorting {
		case .dateAdded: self = .dateAdded
		case .title: self = .title
		case .artists: self = .artists
		case .album: self = .album
		case .duration: self = .duration
		case .popularity: self = .popularity
		case .albumReleaseDate: self = .albumReleaseDate
		}
	}
}

nonisolated extension MediaVideoSorting {
	init(_ sorting: VideoSorting) {
		switch sorting {
		case .dateAdded: self = .dateAdded
		case .title: self = .title
		case .artists: self = .artists
		case .releaseDate: self = .releaseDate
		case .duration: self = .duration
		case .popularity: self = .popularity
		}
	}
}

nonisolated extension MediaPlaylistSorting {
	init(_ sorting: PlaylistSorting) {
		switch sorting {
		case .dateAdded: self = .dateAdded
		case .title: self = .title
		case .lastUpdated: self = .lastUpdated
		case .created: self = .created
		case .numberOfTracks: self = .numberOfTracks
		case .duration: self = .duration
		case .type: self = .type
		case .popularity: self = .popularity
		case .creator: self = .creator
		}
	}
}
