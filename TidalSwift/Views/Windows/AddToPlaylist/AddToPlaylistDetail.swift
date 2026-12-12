import SwiftUI
import OSLog

private let logger = Logger(category: "AddToPlaylistDetail")

struct AddToPlaylistDetail: View {
	let playlist: MediaPlaylist
	let items: [MediaPlaylistItem]
	let player: Player
	let onAdded: () -> Void

	@Environment(Offline.self) private var offline: Offline?
	@Environment(ViewState.self) private var viewState
	@Environment(AccountBrowser.self) private var browser

	@State private var playlistItems: [MediaPlaylistEntry]?
	@State private var loadingState: LoadingState = .loading
	@State private var isAdding = false
	@State private var failed = false

	private var newItems: [MediaPlaylistItem] {
		let existing = Set(playlistItems?.map(\.item.mediaID) ?? [])
		var seen = Set<MediaID>()
		return items.filter { !existing.contains($0.mediaID) && seen.insert($0.mediaID).inserted }
	}

	var body: some View {
		VStack(spacing: 0) {
			ColumnHeaderBar(title: playlist.title) {
				ColumnSubtitleText(text: subtitle)
			} trailingContent: {
				if isAdding {
					ProgressView()
						.controlSize(.small)
				}
				Button {
					add()
				} label: {
					Text(newItems.isEmpty ? "Already Added" : "Add \(newItems.countDescription)")
						.lineLimit(1)
				}
				.buttonStyle(.borderedProminent)
				.controlSize(.regular)
				.keyboardShortcut(.defaultAction)
				.disabled(newItems.isEmpty || isAdding || playlistItems == nil)
			}

			if let playlistItems {
				BookletLayout {
					if playlistItems.isEmpty {
						Text("No Tracks Yet")
							.font(.system(size: 13))
							.foregroundStyle(.secondary)
							.frame(maxWidth: .infinity, maxHeight: .infinity)
					} else {
						ScrollView {
							TrackList(
								items: playlistItems,
								showCover: true,
								showAlbumTrackNumber: false,
								showArtist: true,
								showAlbum: false,
								playlist: nil,
								player: player,
								opensTracks: false
							)
							.frame(maxWidth: .infinity, alignment: .leading)
							.columnContentPadding(horizontal: false)
						}
					}
				} info: { width in
					PlaylistInfoColumn(playlist: playlist, items: playlistItems, width: width)
				}
			} else if loadingState == .loading {
				ProgressView()
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				Text("Couldn't load the playlist")
					.font(.system(size: 13))
					.foregroundStyle(.secondary)
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			}
		}
		.loadingTask {
			loadingState = .loading
			playlistItems = try? await browser.service.playlistItems(playlist.id)
			loadingState = playlistItems == nil ? .error : .successful
		}
	}

	private var subtitle: String {
		if failed {
			return "\(browser.service.descriptor.displayName) didn't accept the change. Try again later."
		}
		let duplicateCount = items.count - newItems.count
		guard playlistItems != nil, duplicateCount > 0 else {
			return "\(items.countDescription) to add"
		}
		return newItems.isEmpty
			? "Everything is in this playlist already"
			: "\(duplicateCount) already in this playlist, which won't be added again"
	}

	private func add() {
		let ids = newItems.map(\.mediaID)
		guard !ids.isEmpty else { return }
		let service = browser.service
		isAdding = true
		failed = false
		Task {
			logger.debug("Add \(ids.count) items to \(playlist.title)")
			let success = await viewState.loading { (try? await service.addTracks(ids, to: playlist.id, allowDuplicates: false)) != nil }
			isAdding = false
			guard success else {
				logger.error("The service didn't add to \(playlist.title)")
				failed = true
				return
			}
			let updated = try? await service.playlist(playlist.id)
			offline?.syncPlaylist(playlist.id)
			viewState.playlistChanged(id: playlist.id, playlist: updated)
			onAdded()
		}
	}
}
