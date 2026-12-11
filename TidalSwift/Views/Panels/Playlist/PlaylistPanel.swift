//
//  PlaylistPanel.swift
//  SwiftUI Player
//
//  Created by Melvin Gundlach on 02.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "PlaylistPanel")

struct PlaylistPanel: View {
	let session: Session
	let player: Player

	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(LibraryState.self) private var library
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(\.columnID) private var columnID

	@State private var isOffline = false
	@State private var isDownloading = false
	@State private var draft: PlaylistDraft?
	@State private var isSaving = false

	private var currentView: TidalSwiftView? {
		viewState.view(id: columnID)
	}

	private func isOwn(_ playlist: Playlist) -> Bool {
		playlist.creator.id == session.userId
	}

	var body: some View {
		VStack(spacing: 0) {
			let playlist = currentView?.playlist
			let items = currentView?.playlistItems

			if let playlist {
				header(for: playlist, items: items)
			} else {
				ColumnHeaderBar(title: "Playlist")
			}

			if let playlist, let items {
				BookletLayout {
					if draft != nil {
						PlaylistEditList(items: draftItems, session: session)
					} else if items.isEmpty {
						Text(currentView?.loadingState == .loading ? "" : "No Tracks")
							.font(.system(size: 13))
							.foregroundStyle(.secondary)
							.frame(maxWidth: .infinity, maxHeight: .infinity)
					} else {
						ScrollView {
							TrackList(
								items: items,
								showCover: true,
								showAlbumTrackNumber: false,
								showArtist: true,
								showAlbum: true,
								playlist: isOwn(playlist) ? playlist : nil,
								session: session,
								player: player
							)
							.frame(maxWidth: .infinity, alignment: .leading)
							.columnContentPadding(horizontal: false)
						}
					}
				} info: { width in
					PlaylistInfoColumn(
						playlist: playlist,
						items: items,
						width: width,
						session: session,
						draft: draft.map { current in
							Binding(get: { draft ?? current }, set: { if draft != nil { draft = $0 } })
						},
						isOffline: isOffline,
						onDelete: {
							playlistEditingValues.playlist = playlist
							playlistEditingValues.showDeleteModal = true
						}
					)
					.disabled(isSaving)
					.onExitCommand {
						if draft != nil {
							cancelEditing()
						}
					}
				}
			} else if currentView?.loadingState != .loading {
				PanelUnavailable(title: "Playlist Unavailable")
			}
		}
		.onChange(of: currentView?.playlist?.uuid) {
			draft = nil
		}
		.task(id: currentView?.playlist?.uuid) {
			guard let playlist = currentView?.playlist else { return }
			isOffline = offline.isPlaylistOffline(playlist: playlist)
		}
		.onChange(of: playlistEditingValues.playlistToEdit, initial: true) {
			startEditingIfRequested()
		}
		.onChange(of: currentView?.loadingState) {
			startEditingIfRequested()
		}
	}

	@ViewBuilder
	private func header(for playlist: Playlist, items: [PlaylistItem]?) -> some View {
		ColumnHeaderBar(title: draft.map { $0.trimmedTitle.isEmpty ? playlist.title : $0.trimmedTitle } ?? playlist.title) {
			if let creator = creatorName(of: playlist) {
				HStack(spacing: Inline.spacing) {
					Text("By")
						.foregroundStyle(.secondary)
					Text(creator)
				}
				.font(.system(size: 12))
				.lineLimit(1)
			}
		} trailingContent: {
			if draft != nil {
				editingButtons(for: playlist, items: items ?? [])
			} else {
				let tracks = items?.compactMap(\.track) ?? []
				HeaderActions {
					if !tracks.isEmpty {
						HeaderPlayButton(tracks: tracks, player: player, viewState: viewState)
					}
					libraryOrEditButton(for: playlist, items: items)
				} more: {
					HeaderDownloadButton(isOffline: isOffline, isDownloading: isDownloading) {
						toggleDownload(playlist)
					}
					HeaderShareButton(url: playlist.url, title: playlist.title)
				}
			}
		}
	}

	private func creatorName(of playlist: Playlist) -> String? {
		if isOwn(playlist) {
			return "You"
		}
		if let name = playlist.creator.name, !name.isEmpty {
			return name
		}
		return playlist.type == .editorial ? "TIDAL" : nil
	}

	private func editingButtons(for playlist: Playlist, items: [PlaylistItem]) -> some View {
		HStack(spacing: Panel.groupSpacing) {
			Button("Cancel") {
				cancelEditing()
			}
			.keyboardShortcut(.cancelAction)
			.font(.system(size: 12))
			.buttonStyle(.plain)
			Button("Done") {
				save(playlist, originalItems: items)
			}
			.keyboardShortcut(.defaultAction)
			.buttonStyle(.borderedProminent)
			.controlSize(.small)
			.disabled(draft?.trimmedTitle.isEmpty ?? true)
		}
		.disabled(isSaving)
	}

	@ViewBuilder
	private func libraryOrEditButton(for playlist: Playlist, items: [PlaylistItem]?) -> some View {
		if isOwn(playlist) {
			Button {
				startEditing(playlist, items: items ?? [])
			} label: {
				Text("Edit")
					.font(.system(size: 12))
			}
			.buttonStyle(.plain)
			.disabled(items == nil)
			.help("Edit the playlist's details and tracks")
		} else {
			HeaderLibraryButton(isInLibrary: library.contains(playlist: playlist)) {
				library.add(playlist: playlist)
			}
		}
	}

	private var draftItems: Binding<[PlaylistItem]> {
		Binding(
			get: { draft?.items ?? [] },
			set: { draft?.items = $0 }
		)
	}

	private func cancelEditing() {
		#if canImport(AppKit)
		NSApp.keyWindow?.makeFirstResponder(nil)
		#endif
		withAnimation(Expansion.animation) {
			draft = nil
		}
	}

	private func startEditing(_ playlist: Playlist, items: [PlaylistItem]) {
		guard isOwn(playlist) else { return }
		withAnimation(Expansion.animation) {
			draft = PlaylistDraft(playlist: playlist, items: items)
		}
	}

	private func startEditingIfRequested() {
		guard let requested = playlistEditingValues.playlistToEdit,
			  let playlist = currentView?.playlist, playlist.uuid == requested,
			  currentView?.loadingState != .loading,
			  let items = currentView?.playlistItems
		else { return }
		playlistEditingValues.playlistToEdit = nil
		startEditing(playlist, items: items)
	}

	private func toggleDownload(_ playlist: Playlist) {
		Task {
			if isOffline {
				await offline.remove(playlist: playlist)
				isDownloading = false
				isOffline = false
			} else {
				isDownloading = true
				await offline.add(playlist: playlist)
				isOffline = true
			}
			viewState.refreshCurrentView()
		}
	}

	private func save(_ playlist: Playlist, originalItems: [PlaylistItem]) {
		guard let draft, !draft.trimmedTitle.isEmpty else { return }
		let uuid = playlist.uuid
		isSaving = true
		Task {
			let succeeded = await viewState.loading { await draft.apply(to: playlist, originalItems: originalItems, with: session.playlistEditing) }
			if draft.renames(playlist) && isOffline {
				await offline.remove(playlist: playlist)
				isOffline = false
			}

			let updated = await session.playlist(playlistId: uuid)
			viewState.playlistChanged(uuid: uuid, playlist: updated, items: succeeded ? draft.items : nil)
			if draft.renames(playlist) || draft.changesVisibility(of: playlist) {
				_ = await library.load(.playlist)
			}

			isSaving = false
			withAnimation(Expansion.animation) {
				self.draft = nil
			}
			if !succeeded {
				logger.error("Tidal didn't accept all changes to \(playlist.title)")
				playlistEditingValues.failedChange = "Couldn't Save All Changes"
			}
		}
	}
}
