import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "NewPlaylistDetail")

struct NewPlaylistDetail: View {
	let items: [MediaPlaylistItem]
	let onCreated: (MediaPlaylist) -> Void

	@Environment(LibraryState.self) private var library
	@Environment(ViewState.self) private var viewState
	@Environment(AccountBrowser.self) private var browser

	@State private var draft = PlaylistDraft()
	@State private var isCreating = false
	@State private var failure: String?

	private var trimmedTitle: String {
		draft.trimmedTitle
	}

	var body: some View {
		VStack(spacing: 0) {
			ColumnHeaderBar(title: trimmedTitle.isEmpty ? "New Playlist" : trimmedTitle) {
				ColumnSubtitleText(text: failure ?? "\(items.countDescription) to add")
			} trailingContent: {
				if isCreating {
					ProgressView()
						.controlSize(.small)
				}
				Button("Create Playlist") {
					create()
				}
				.buttonStyle(.borderedProminent)
				.keyboardShortcut(.defaultAction)
				.disabled(trimmedTitle.isEmpty || isCreating)
			}

			ScrollView {
				PlaylistDetailsFields(draft: $draft, focusesTitle: true, showsVisibility: browser.session != nil)
					.frame(width: 320)
					.frame(maxWidth: .infinity)
					.padding(.vertical, Panel.sectionSpacing)
			}
			.disabled(isCreating)
		}
	}

	private func create() {
		guard !trimmedTitle.isEmpty else { return }
		isCreating = true
		failure = nil
		let service = browser.service
		let session = browser.session
		let title = trimmedTitle
		Task {
			defer { isCreating = false }
			guard let playlist = await viewState.loading({ try? await service.createPlaylist(title: title, description: draft.description) }) else {
				logger.error("Error creating Playlist")
				failure = "Couldn't create the playlist. Try again later."
				return
			}
			library.playlistCreated(playlist)
			if let session, draft.isPublic != playlist.isPublic {
				_ = await session.playlistEditing.setPublic(draft.isPublic, playlistId: playlist.id.value)
			}
			let ids = items.map(\.mediaID)
			var added = true
			if !ids.isEmpty {
				added = (try? await service.addTracks(ids, to: playlist.id, allowDuplicates: false)) != nil
			}
			guard added else {
				logger.error("The service didn't add to the new playlist \(playlist.title)")
				failure = "The playlist was created, but \(service.descriptor.displayName) didn't add the tracks to it."
				return
			}
			onCreated(playlist)
		}
	}
}
