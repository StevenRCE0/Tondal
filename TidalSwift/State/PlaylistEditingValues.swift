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
	var showAddTracksModal: Bool = false
	/// The tracks and videos to add, or the one to remove
	var items: [PlaylistItem] = []
	
	/// Sets the tracks to add, or the one to remove
	func set(tracks: [Track]) {
		items = tracks.map(PlaylistItem.track)
	}
	
	var showRemoveTracksModal: Bool = false
	var indexToRemove: Int?
	
	var showDeleteModal: Bool = false
	var showEditModal: Bool = false
	var playlist: Playlist?
	
	/// Creating or renaming a folder of the favorite playlists
	var folderSheet: PlaylistFolderSheet?
	/// A folder of the favorite playlists to delete, once confirmed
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
