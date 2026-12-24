import Foundation

private func byTitle<T>(_ title: KeyPath<T, String>) -> (T, T) -> Bool {
	{ $0[keyPath: title].lowercased() < $1[keyPath: title].lowercased() }
}

extension [MediaAlbum] {
	func sortedAlbums(by sorting: MediaAlbumSorting, randomOrder: RandomOrder) -> [MediaAlbum] {
		switch sorting {
		case .dateAdded:
			self
		case .title:
			sorted(by: byTitle(\.title))
		case .artists:
			sorted { ($0.artists.formArtistString().lowercased(), $0.title.lowercased()) < ($1.artists.formArtistString().lowercased(), $1.title.lowercased()) }
		case .releaseDate:
			sorted { ($0.releaseDate ?? .distantPast, $0.title.lowercased()) < ($1.releaseDate ?? .distantPast, $1.title.lowercased()) }
		case .duration:
			sorted { ($0.duration ?? 0, $0.title.lowercased()) < ($1.duration ?? 0, $1.title.lowercased()) }
		case .popularity:
			sorted { ($0.popularity ?? 0, $0.title.lowercased()) < ($1.popularity ?? 0, $1.title.lowercased()) }
		case .random:
			randomOrder.sorted(self)
		}
	}
}

extension [MediaArtist] {
	func sortedArtists(by sorting: MediaArtistSorting, randomOrder: RandomOrder) -> [MediaArtist] {
		switch sorting {
		case .dateAdded:
			self
		case .name:
			sorted(by: byTitle(\.name))
		case .popularity:
			sorted { ($0.popularity ?? 0, $0.name.lowercased()) < ($1.popularity ?? 0, $1.name.lowercased()) }
		case .random:
			randomOrder.sorted(self)
		}
	}
}

extension [MediaTrack] {
	func sortedTracks(by sorting: MediaTrackSorting, randomOrder: RandomOrder) -> [MediaTrack] {
		switch sorting {
		case .dateAdded:
			self
		case .title:
			sorted(by: byTitle(\.title))
		case .artists:
			sorted { ($0.artists.formArtistString().lowercased(), $0.title.lowercased()) < ($1.artists.formArtistString().lowercased(), $1.title.lowercased()) }
		case .album:
			sorted { ($0.album?.title.lowercased() ?? "", $0.discNumber ?? 0, $0.trackNumber ?? 0) < ($1.album?.title.lowercased() ?? "", $1.discNumber ?? 0, $1.trackNumber ?? 0) }
		case .duration:
			sorted { ($0.duration, $0.title.lowercased()) < ($1.duration, $1.title.lowercased()) }
		case .popularity:
			sorted { ($0.popularity ?? 0, $0.title.lowercased()) < ($1.popularity ?? 0, $1.title.lowercased()) }
		case .albumReleaseDate:
			sorted { ($0.album?.releaseDate ?? .distantPast, $0.album?.title.lowercased() ?? "", $0.trackNumber ?? 0) < ($1.album?.releaseDate ?? .distantPast, $1.album?.title.lowercased() ?? "", $1.trackNumber ?? 0) }
		case .random:
			randomOrder.sorted(self)
		}
	}
}

extension [MediaVideo] {
	func sortedVideos(by sorting: MediaVideoSorting, randomOrder: RandomOrder) -> [MediaVideo] {
		switch sorting {
		case .dateAdded:
			self
		case .title:
			sorted(by: byTitle(\.title))
		case .artists:
			sorted { ($0.artists.formArtistString().lowercased(), $0.title.lowercased()) < ($1.artists.formArtistString().lowercased(), $1.title.lowercased()) }
		case .releaseDate:
			sorted { ($0.releaseDate ?? .distantPast, $0.title.lowercased()) < ($1.releaseDate ?? .distantPast, $1.title.lowercased()) }
		case .duration:
			sorted { ($0.duration, $0.title.lowercased()) < ($1.duration, $1.title.lowercased()) }
		case .popularity:
			sorted { ($0.popularity ?? 0, $0.title.lowercased()) < ($1.popularity ?? 0, $1.title.lowercased()) }
		case .random:
			randomOrder.sorted(self)
		}
	}
}

extension [MediaPlaylist] {
	func sortedPlaylists(by sorting: MediaPlaylistSorting, randomOrder: RandomOrder) -> [MediaPlaylist] {
		switch sorting {
		case .dateAdded:
			self
		case .title:
			sorted(by: byTitle(\.title))
		case .lastUpdated:
			sorted { ($0.lastUpdated ?? .distantPast, $0.title.lowercased()) < ($1.lastUpdated ?? .distantPast, $1.title.lowercased()) }
		case .created:
			sorted { ($0.created ?? .distantPast, $0.title.lowercased()) < ($1.created ?? .distantPast, $1.title.lowercased()) }
		case .numberOfTracks:
			sorted { ($0.trackCount, $0.title.lowercased()) < ($1.trackCount, $1.title.lowercased()) }
		case .duration:
			sorted { ($0.duration ?? 0, $0.title.lowercased()) < ($1.duration ?? 0, $1.title.lowercased()) }
		case .type:
			sorted { ($0.kind.rawValue, $0.title.lowercased()) < ($1.kind.rawValue, $1.title.lowercased()) }
		case .popularity:
			sorted { ($0.popularity ?? 0, $0.title.lowercased()) < ($1.popularity ?? 0, $1.title.lowercased()) }
		case .creator:
			sorted { ($0.creatorName ?? "zzzzzzzzzz", $0.title.lowercased()) < ($1.creatorName ?? "zzzzzzzzzz", $1.title.lowercased()) }
		case .random:
			randomOrder.sorted(self)
		}
	}
}
