//
//  SortingState.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.03.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

@Observable
final class SortingState {
	// Library
	var libraryPlaylistSorting: PlaylistSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryPlaylistReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	/// Shows the playlists in their folders, instead of all in one grid
	var libraryPlaylistShowsFolders: Bool = true { didSet { hasUnsavedChanges = true } }
	
	var libraryAlbumSorting: AlbumSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryAlbumReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var libraryTrackSorting: TrackSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryTrackReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var libraryVideoSorting: VideoSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryVideoReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var libraryArtistSorting: ArtistSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryArtistReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	// Offline
	var offlinePlaylistSorting: PlaylistSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlinePlaylistReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var offlineAlbumSorting: AlbumSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlineAlbumReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var offlineTrackSorting: TrackSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlineTrackReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var offlineVideoSorting: VideoSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlineVideoReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	@ObservationIgnored var hasUnsavedChanges = false
}

struct CodableSortingState: Codable {
	// Library
	var libraryPlaylistSorting: PlaylistSorting
	var libraryPlaylistReversed: Bool
	
	var libraryAlbumSorting: AlbumSorting
	var libraryAlbumReversed: Bool
	
	var libraryTrackSorting: TrackSorting
	var libraryTrackReversed: Bool
	
	var libraryVideoSorting: VideoSorting
	var libraryVideoReversed: Bool
	
	var libraryArtistSorting: ArtistSorting
	var libraryArtistReversed: Bool
	
	// Offline
	var offlinePlaylistSorting: PlaylistSorting
	var offlinePlaylistReversed: Bool
	
	var offlineAlbumSorting: AlbumSorting
	var offlineAlbumReversed: Bool
	
	var offlineTrackSorting: TrackSorting
	var offlineTrackReversed: Bool
	
	// Optional, as states saved before offline videos lack them
	var offlineVideoSorting: VideoSorting?
	var offlineVideoReversed: Bool?
	
	// Optional, as states saved before playlist folders lack it
	var libraryPlaylistShowsFolders: Bool?
	
	/// Keys from before the rename to Library, so saved states decode
	private enum CodingKeys: String, CodingKey {
		case libraryPlaylistSorting = "favoritePlaylistSorting", libraryPlaylistReversed = "favoritePlaylistReversed"
		case libraryAlbumSorting = "favoriteAlbumSorting", libraryAlbumReversed = "favoriteAlbumReversed"
		case libraryTrackSorting = "favoriteTrackSorting", libraryTrackReversed = "favoriteTrackReversed"
		case libraryVideoSorting = "favoriteVideoSorting", libraryVideoReversed = "favoriteVideoReversed"
		case libraryArtistSorting = "favoriteArtistSorting", libraryArtistReversed = "favoriteArtistReversed"
		case offlinePlaylistSorting, offlinePlaylistReversed
		case offlineAlbumSorting, offlineAlbumReversed
		case offlineTrackSorting, offlineTrackReversed
		case offlineVideoSorting, offlineVideoReversed
		case libraryPlaylistShowsFolders = "favoritePlaylistShowsFolders"
	}
}
