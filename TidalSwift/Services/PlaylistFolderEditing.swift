//
//  PlaylistFolderEditing.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 30.11.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "PlaylistFolderEditing")

/// Changes to the folders of the library's playlists, which then show the result
extension ViewState {
	/// - Parameter parentId: Nil for the root
	@discardableResult
	func createFolder(name: String, in parentId: String?) async -> PlaylistFolder? {
		guard let folder = await session?.playlistFolders.create(name: name, in: parentId) ?? nil else {
			logger.error("Couldn't create a folder")
			return nil
		}
		await playlistFoldersChanged()
		return folder
	}
	
	func renameFolder(_ folder: PlaylistFolder, to name: String) async -> Bool {
		guard await session?.playlistFolders.rename(folderId: folder.id, to: name) == true else {
			logger.error("Couldn't rename folder \(folder.id, privacy: .public)")
			return false
		}
		await playlistFoldersChanged()
		return true
	}
	
	/// Moves a playlist or folder into a folder
	/// - Parameter folderId: Nil for the root
	@discardableResult
	func move(_ item: LibraryPlaylistItem, to folderId: String?) async -> Bool {
		let success = switch item {
		case let .playlist(playlist, _, _):
			await session?.playlistFolders.move(playlists: [playlist.id.value], to: folderId)
		case let .folder(folder):
			await session?.playlistFolders.move(folderId: folder.id, to: folderId)
		}
		guard success == true else {
			logger.error("Couldn't move into folder \(folderId ?? "root", privacy: .public)")
			return false
		}
		await playlistFoldersChanged()
		return true
	}
	
	/// Deletes a folder. Its playlists and folders move to the root.
	func deleteFolder(_ folder: PlaylistFolder) async -> Bool {
		guard await session?.playlistFolders.delete(folderId: folder.id) == true else {
			logger.error("Couldn't delete folder \(folder.id, privacy: .public)")
			return false
		}
		await playlistFoldersChanged()
		return true
	}
	
	/// Creates a playlist in a folder
	/// - Parameters:
	///   - folderId: Nil for the root
	///   - created: Told as soon as Tidal created it, before it's moved into the folder and the folders are reloaded
	func createPlaylist(
		title: String,
		description: String,
		in folderId: String?,
		created: (MediaPlaylist) -> Void = { _ in }
	) async -> MediaPlaylist? {
		guard let playlist = try? await service.createPlaylist(title: title, description: description) else {
			logger.error("Couldn't create a playlist")
			return nil
		}
		created(playlist)
		if let folderId, await session?.playlistFolders.move(playlists: [playlist.id.value], to: folderId) != true {
			// The playlist exists anyway, so it's shown at the root
			logger.error("Couldn't move the new playlist into folder \(folderId, privacy: .public)")
		}
		await playlistFoldersChanged()
		return playlist
	}
}
