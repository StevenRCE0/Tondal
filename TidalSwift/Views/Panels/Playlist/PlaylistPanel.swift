import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "PlaylistPanel")

struct PlaylistPanel: View {
	let player: Player

	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(\.columnID) private var columnID

	@State private var isOffline = false
	@State private var isDownloading = false
	@State private var draft: PlaylistDraft?
	@State private var isSaving = false

	private var currentView: TidalSwiftView? {
		viewState.view(id: columnID)
	}

	private func isOwn(_ playlist: MediaPlaylist) -> Bool {
		playlist.isOwnedByUser && browser.canEditPlaylists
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
					if items.isEmpty && draft == nil {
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
								player: player,
								editing: draft != nil ? draftItems : nil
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
				PanelUnavailable(
					title: "Playlist Unavailable",
					offlineMessage: "This playlist isn't downloaded. Connect to the internet to load it."
				)
			}
		}
		.reloadsWhenOnline()
		.onChange(of: currentView?.playlist?.id) {
			draft = nil
		}
		.task(id: currentView?.playlist?.id) {
			guard let playlist = currentView?.playlist else { return }
			isOffline = offline?.isOffline(playlist: playlist.id) ?? false
		}
		.onChange(of: playlistEditingValues.playlistToEdit, initial: true) {
			startEditingIfRequested()
		}
		.onChange(of: currentView?.loadingState) {
			startEditingIfRequested()
		}
	}

	@ViewBuilder
	private func header(for playlist: MediaPlaylist, items: [MediaPlaylistEntry]?) -> some View {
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
				let tracks = items?.compactMap(\.item.track) ?? []
				HeaderActions {
					if !tracks.isEmpty {
						HeaderPlayButton(tracks: tracks, player: player, viewState: viewState)
					}
					libraryOrEditButton(for: playlist, items: items)
				} more: {
					if offline != nil {
						HeaderDownloadButton(isOffline: isOffline, isDownloading: isDownloading) {
							toggleDownload(playlist)
						}
					}
					HeaderShareButton(url: playlist.webURL, title: playlist.title)
				}
			}
		}
	}

	private func creatorName(of playlist: MediaPlaylist) -> String? {
		if playlist.isOwnedByUser {
			return "You"
		}
		if let name = playlist.creatorName, !name.isEmpty {
			return name
		}
		return playlist.kind == .editorial ? browser.service.descriptor.displayName.uppercased() : nil
	}

	private func editingButtons(for playlist: MediaPlaylist, items: [MediaPlaylistEntry]) -> some View {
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
	private func libraryOrEditButton(for playlist: MediaPlaylist, items: [MediaPlaylistEntry]?) -> some View {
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
		} else if library.isEditable {
			HeaderLibraryButton(isInLibrary: library.contains(playlist.id)) {
				library.add(playlist: playlist)
			}
		}
	}

	private var draftItems: Binding<[MediaPlaylistEntry]> {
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

	private func startEditing(_ playlist: MediaPlaylist, items: [MediaPlaylistEntry]) {
		guard isOwn(playlist) else { return }
		withAnimation(Expansion.animation) {
			draft = PlaylistDraft(playlist: playlist, items: items)
		}
	}

	private func startEditingIfRequested() {
		guard let requested = playlistEditingValues.playlistToEdit,
			  let playlist = currentView?.playlist, playlist.id == requested,
			  currentView?.loadingState != .loading,
			  let items = currentView?.playlistItems
		else { return }
		playlistEditingValues.playlistToEdit = nil
		startEditing(playlist, items: items)
	}

	private func toggleDownload(_ playlist: MediaPlaylist) {
		guard let offline else { return }
		Task {
			if isOffline {
				await offline.remove(playlist: playlist.id)
				isDownloading = false
				isOffline = false
			} else {
				isDownloading = true
				await offline.add(playlist: playlist.id)
				isOffline = true
			}
			viewState.refreshCurrentView()
		}
	}

	private func save(_ playlist: MediaPlaylist, originalItems: [MediaPlaylistEntry]) {
		guard let draft, !draft.trimmedTitle.isEmpty else { return }
		let id = playlist.id
		let service = browser.service
		let session = browser.session
		isSaving = true
		Task {
			let succeeded = await viewState.loading { await draft.apply(to: playlist, originalItems: originalItems, service: service, session: session) }
			if draft.renames(playlist) && isOffline {
				await offline?.remove(playlist: id)
				isOffline = false
			}

			let updated = try? await service.playlist(id)
			viewState.playlistChanged(id: id, playlist: updated, items: succeeded ? draft.items : nil)
			if draft.renames(playlist) || draft.changesVisibility(of: playlist) {
				_ = await library.load(.playlist)
			}

			isSaving = false
			withAnimation(Expansion.animation) {
				self.draft = nil
			}
			if !succeeded {
				logger.error("The service didn't accept all changes to \(playlist.title)")
				playlistEditingValues.failedChange = "Couldn't Save All Changes"
			}
		}
	}
}
