//
//  ViewCache.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 26.11.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import Foundation

nonisolated struct ViewCache: Codable {
	var searchResponses: [String: MediaSearchResults] = [:]
	
	var newReleases: [MediaAlbum]?
	var mixes: [MediaMix]?
	
	var libraryArtists: [MediaArtist]?
	var libraryAlbums: [MediaAlbum]?
	var libraryPlaylists: [MediaPlaylist]?
	/// The library's playlists with their folders, as the library has the playlists. Only Tidal has folders.
	var playlistFolderItems: [LibraryPlaylistItem]?
	/// The folders as Tidal had them when they were loaded, which `playlistFolderItems` is made from
	var loadedPlaylistFolderItems: [LibraryPlaylistItem]?
	var libraryTracks: [MediaTrack]?
	var libraryVideos: [MediaVideo]?
	
	var mixTracks: [MediaID: [MediaTrack]] = [:]
	var artistTopTracks: [MediaID: [MediaTrack]] = [:]
	var artistAlbums: [MediaID: [MediaAlbum]] = [:]
	var artistAlbumsEpsAndSingles: [MediaID: [MediaAlbum]] = [:]
	var artistAlbumsAppearances: [MediaID: [MediaAlbum]] = [:]
	var artistVideos: [MediaID: [MediaVideo]] = [:]
	var albumTracks: [MediaID: [MediaTrack]] = [:]
	var playlistItems: [MediaID: [MediaPlaylistEntry]] = [:]
}
