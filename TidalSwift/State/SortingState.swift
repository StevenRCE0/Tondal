//
//  SortingState.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.03.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation

@Observable
final class SortingState {
	// Library
	var libraryPlaylistSorting: MediaPlaylistSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryPlaylistReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	/// Shows the playlists in their folders, instead of all in one grid
	var libraryPlaylistShowsFolders: Bool = true { didSet { hasUnsavedChanges = true } }
	
	var libraryAlbumSorting: MediaAlbumSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryAlbumReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var libraryTrackSorting: MediaTrackSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryTrackReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var libraryVideoSorting: MediaVideoSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryVideoReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var libraryArtistSorting: MediaArtistSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var libraryArtistReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	// Offline
	var offlinePlaylistSorting: MediaPlaylistSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlinePlaylistReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var offlineAlbumSorting: MediaAlbumSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlineAlbumReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var offlineTrackSorting: MediaTrackSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlineTrackReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	var offlineVideoSorting: MediaVideoSorting = .dateAdded { didSet { hasUnsavedChanges = true } }
	var offlineVideoReversed: Bool = false { didSet { hasUnsavedChanges = true } }
	
	@ObservationIgnored var hasUnsavedChanges = false
}

struct CodableSortingState: Codable {
	// Library
	var libraryPlaylistSorting: MediaPlaylistSorting
	var libraryPlaylistReversed: Bool
	
	var libraryAlbumSorting: MediaAlbumSorting
	var libraryAlbumReversed: Bool
	
	var libraryTrackSorting: MediaTrackSorting
	var libraryTrackReversed: Bool
	
	var libraryVideoSorting: MediaVideoSorting
	var libraryVideoReversed: Bool
	
	var libraryArtistSorting: MediaArtistSorting
	var libraryArtistReversed: Bool
	
	// Offline
	var offlinePlaylistSorting: MediaPlaylistSorting
	var offlinePlaylistReversed: Bool
	
	var offlineAlbumSorting: MediaAlbumSorting
	var offlineAlbumReversed: Bool
	
	var offlineTrackSorting: MediaTrackSorting
	var offlineTrackReversed: Bool
	
	// Optional, as states saved before offline videos lack them
	var offlineVideoSorting: MediaVideoSorting?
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
