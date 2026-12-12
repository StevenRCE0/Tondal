import Foundation
import Observation

/// The state of one main window of an account: its columns and the sheets and dialogs it shows.
/// The account's library, sorting and downloads are shared by its windows, see ``AccountBrowser``.
@Observable
final class BrowserWindow {
	let id: UUID
	let viewState: ViewState
	let playlistEditingValues = PlaylistEditingValues()

	init(id: UUID, viewState: ViewState) {
		self.id = id
		self.viewState = viewState
		playlistEditingValues.showAddTracksModal = false
		playlistEditingValues.showRemoveTracksModal = false
		playlistEditingValues.showDeleteModal = false
		playlistEditingValues.folderSheet = nil
	}

	func closeModals() {
		playlistEditingValues.showAddTracksModal = false
		playlistEditingValues.showRemoveTracksModal = false
		playlistEditingValues.showDeleteModal = false
		playlistEditingValues.folderSheet = nil
	}
}
