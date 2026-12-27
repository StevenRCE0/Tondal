//
//  PlaylistFolderItems.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 30.11.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

/// A folder or a playlist among the library's playlists. Only Tidal has folders; every other provider's playlists are at the root.
nonisolated enum LibraryPlaylistItem: Codable, Equatable, Sendable {
	case folder(PlaylistFolder)
	/// - Parameters:
	///   - folderId: The folder it is in, nil at the root
	///   - addedAt: When it was put into its folder
	case playlist(MediaPlaylist, folderId: String?, addedAt: Date?)
	
	/// The folder it is in, nil at the root
	var folderId: String? {
		switch self {
		case let .folder(folder): folder.parentId
		case let .playlist(_, folderId, _): folderId
		}
	}
}

nonisolated extension PlaylistFolderItem {
	func media(userId: Int?) -> LibraryPlaylistItem {
		switch self {
		case let .folder(folder):
			.folder(folder)
		case let .playlist(playlist, folderId, addedAt):
			.playlist(playlist.media(userId: userId), folderId: folderId, addedAt: addedAt)
		}
	}
}

/// Reading the tree of the library's playlists and their folders
nonisolated extension Array where Element == LibraryPlaylistItem {
	var playlists: [MediaPlaylist] {
		compactMap { item in
			if case let .playlist(playlist, _, _) = item { playlist } else { nil }
		}
	}
	
	var folders: [PlaylistFolder] {
		compactMap { item in
			if case let .folder(folder) = item { folder } else { nil }
		}
	}
	
	/// The playlists directly in a folder, or at the root for nil
	func playlists(in folderId: String?) -> [MediaPlaylist] {
		filter { $0.folderId == folderId }.playlists
	}
	
	/// The folders directly in a folder, or at the root for nil, by name
	func folders(in folderId: String?) -> [PlaylistFolder] {
		filter { $0.folderId == folderId }.folders
			.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
	}
	
	func folder(id: String) -> PlaylistFolder? {
		folders.first { $0.id == id }
	}
	
	/// The folder a playlist is in, `.some(nil)` at the root, nil if it isn't among the library's playlists
	func folderId(ofPlaylist id: MediaID) -> String?? {
		for item in self {
			if case let .playlist(playlist, folderId, _) = item, playlist.id == id {
				return .some(folderId)
			}
		}
		return nil
	}
	
	/// The folders from the root down to the given one, including it
	func path(to folderId: String) -> [PlaylistFolder] {
		var path: [PlaylistFolder] = []
		var id: String? = folderId
		while let current = id, let folder = folder(id: current), !path.contains(folder) {
			path.insert(folder, at: 0)
			id = folder.parentId
		}
		return path
	}
}
