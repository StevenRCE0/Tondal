//
//  AddToPlaylistWindow.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

enum AddToPlaylistSelection: Hashable {
	case newPlaylist
	case playlist(String)
}

struct AddToPlaylistView: View {
	static let windowID = "add-to-playlist"

	let session: Session
	let player: Player

	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	#if os(macOS)
	@Environment(\.dismissWindow) private var dismissWindow
	#else
	@Environment(\.dismiss) private var dismiss
	#endif

	@State private var playlists: [Playlist]?
	@State private var loadingState: LoadingState = .loading
	@State private var selection: AddToPlaylistSelection?
	@State private var searchText = ""
	@AppStorage("AddToPlaylistLastPlaylist") private var lastPlaylistId = ""

	private var items: [PlaylistItem] {
		playlistEditingValues.itemsToAdd
	}

	private var filteredPlaylists: [Playlist] {
		let query = searchText.trimmingCharacters(in: .whitespaces)
		guard !query.isEmpty else { return playlists ?? [] }
		return (playlists ?? []).filter {
			$0.title.localizedCaseInsensitiveContains(query)
				|| ($0.description?.localizedCaseInsensitiveContains(query) ?? false)
		}
	}

	var body: some View {
		NavigationSplitView {
			sidebar
				.navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
		} detail: {
			detail
				.frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
				.background(detailBackground)
				#if os(macOS)
				.ignoresSafeArea(.container, edges: .top)
				#endif
		}
		#if os(macOS)
		.toolbar(removing: .title)
		.toolbar(removing: .sidebarToggle)
		.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
		#endif
		.navigationTitle("Add to Playlist")
		.frame(minWidth: 760, minHeight: 440)
		.loadingTask(id: playlistEditingValues.addRequestCount) {
			await loadPlaylists()
		}
	}

	private var sidebar: some View {
		List(selection: $selection) {
			Section {
				Label("New Playlist", systemImage: "plus")
					.tag(AddToPlaylistSelection.newPlaylist)
			}
			Section("Playlists") {
				ForEach(filteredPlaylists) { playlist in
					PlaylistSidebarRow(playlist: playlist, session: session)
						.tag(AddToPlaylistSelection.playlist(playlist.uuid))
				}
			}
		}
		.listStyle(.sidebar)
		.searchable(text: $searchText, placement: .sidebar, prompt: "Search Playlists")
		.overlay {
			if playlists == nil && loadingState == .loading {
				ProgressView()
			} else if playlists == nil {
				Text("Couldn't load playlists")
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
			} else if filteredPlaylists.isEmpty && !searchText.isEmpty {
				Text("No Playlists")
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
			}
		}
	}

	@ViewBuilder
	private var detail: some View {
		switch selection {
		case .newPlaylist:
			NewPlaylistDetail(items: items, session: session) { playlist in
				finish(adding: playlist)
			}
		case let .playlist(uuid):
			if let playlist = playlists?.first(where: { $0.uuid == uuid }) {
				AddToPlaylistDetail(playlist: playlist, items: items, session: session, player: player) {
					finish(adding: playlist)
				}
				.id(uuid)
			} else {
				placeholder
			}
		case nil:
			placeholder
		}
	}

	private var placeholder: some View {
		VStack(spacing: Sheet.fieldSpacing) {
			Text("Choose a Playlist")
				.font(.system(size: 13, weight: .medium))
			Text("\(items.countDescription) to add")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	private var detailBackground: Color {
		#if canImport(AppKit)
		Color(nsColor: .textBackgroundColor)
		#else
		Color(.systemBackground)
		#endif
	}

	private func loadPlaylists() async {
		loadingState = .loading
		let loaded = await session.favorites?.userPlaylists()
		if let loaded {
			playlists = loaded
		}
		loadingState = loaded == nil ? .error : .successful
		if case let .playlist(uuid) = selection, playlists?.contains(where: { $0.uuid == uuid }) ?? false {
			return
		}
		if selection == .newPlaylist {
			return
		}
		if let last = playlists?.first(where: { $0.uuid == lastPlaylistId }) {
			selection = .playlist(last.uuid)
		} else if let first = playlists?.first {
			selection = .playlist(first.uuid)
		} else {
			selection = .newPlaylist
		}
	}

	private func finish(adding playlist: Playlist) {
		lastPlaylistId = playlist.uuid
		#if os(macOS)
		dismissWindow(id: Self.windowID)
		#else
		dismiss()
		#endif
	}
}

struct PlaylistSidebarRow: View {
	let playlist: Playlist
	let session: Session

	var body: some View {
		HStack(spacing: ListRow.iconSpacing) {
			Group {
				if let url = playlist.imageUrl(session: session, resolution: 160) {
					AsyncImage(url: url, maxPixelSize: 80)
						.aspectRatio(contentMode: .fill)
				} else {
					Rectangle()
						.fill(Artwork.placeholder)
						.overlay {
							Image(systemName: "music.note.list")
								.font(.system(size: 10))
								.foregroundStyle(.tertiary)
						}
				}
			}
			.frame(width: 28, height: 28)
			.clipped()
			.cornerRadius(4)
			.accessibilityHidden(true)

			VStack(alignment: .leading, spacing: 1) {
				Text(playlist.title)
					.lineLimit(1)
				Text(playlist.numberOfTracks == 1 ? "1 Track" : "\(playlist.numberOfTracks) Tracks")
					.font(.system(size: 10))
					.foregroundStyle(.secondary)
			}
		}
		.padding(.vertical, 1)
	}
}

extension View {
	func appEnvironment(_ appModel: TidalSwiftAppModel) -> some View {
		self
			.environment(appModel)
			.environment(appModel.streaming)
			.environment(appModel.offline)
			.environment(appModel.library)
			.environment(appModel.viewState)
			.environment(appModel.sortingState)
			.environment(appModel.playlistEditingValues)
			.environment(appModel.player.playbackInfo)
			.environment(appModel.player.queueInfo)
			.environment(appModel.player.audioDeviceManager)
			.environment(appModel.session.helpers.downloadStatus)
	}
}
