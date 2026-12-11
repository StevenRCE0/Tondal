//
//  PlaylistEditingValues.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 25.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

@Observable
final class PlaylistEditingValues {
	/// Opens the Add to Playlist window, with `items`
	var showAddTracksModal: Bool = false {
		didSet {
			if showAddTracksModal {
				itemsToAdd = items
				addRequestCount += 1
			}
		}
	}
	/// The tracks and videos to add, or the one to remove
	var items: [PlaylistItem] = []
	/// What the Add to Playlist window adds, kept apart from `items`, which a removal sets while it's open
	private(set) var itemsToAdd: [PlaylistItem] = []
	/// Counts the requests, so the open window loads the playlists again
	private(set) var addRequestCount = 0

	/// An own playlist whose panel enters edit mode once it's open, by its UUID
	var playlistToEdit: String?
	
	/// Sets the tracks to add, or the one to remove
	func set(tracks: [Track]) {
		items = tracks.map(PlaylistItem.track)
	}
	
	/// Opens the Add to Playlist window with the tracks
	func addToPlaylist(tracks: [Track]) {
		set(tracks: tracks)
		showAddTracksModal = true
	}
	
	/// Opens the Add to Playlist window with the tracks and videos
	func addToPlaylist(items: [PlaylistItem]) {
		self.items = items
		showAddTracksModal = true
	}
	
	/// Asks to remove the item at `index` from one of the user's playlists
	func removeFromPlaylist(_ item: PlaylistItem, at index: Int, of playlist: Playlist?) {
		items = [item]
		indexToRemove = index
		self.playlist = playlist
		showRemoveTracksModal = true
	}
	
	var showRemoveTracksModal: Bool = false
	var indexToRemove: Int?
	
	var showDeleteModal: Bool = false
	var playlist: Playlist?
	
	/// Creating or renaming a folder of the library's playlists
	var folderSheet: PlaylistFolderSheet?
	/// A folder of the library's playlists to delete, once confirmed
	var folderToDelete: PlaylistFolder?
	
	/// What Tidal refused, told in an alert, as the confirmation dialog has closed by then
	var failedChange: String?
	
	/// A removal a menu asks to confirm first, in the alert `PlaylistConfirmations` shows
	var removal: RemovalConfirmation?
}

/// What a removal asks before it goes ahead
struct RemovalConfirmation: Identifiable {
	let id = UUID()
	let title: String
	var message: String? = nil
	/// The alert's red button
	let actionTitle: String
	let action: () -> Void
}

enum PlaylistFolderSheet: Identifiable {
	/// A new folder in a folder, or at the root for nil, into which a playlist or folder can be moved right away
	case newFolder(parentId: String?, moving: PlaylistFolderItem?)
	/// A new playlist in a folder, or at the root for nil
	case newPlaylist(folderId: String?)
	case rename(PlaylistFolder)
	
	var id: String {
		switch self {
		case let .newFolder(parentId, _): "newFolder \(parentId ?? "")"
		case let .newPlaylist(folderId): "newPlaylist \(folderId ?? "")"
		case let .rename(folder): "rename \(folder.id)"
		}
	}
}
