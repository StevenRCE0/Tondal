import SwiftUI
import UniformTypeIdentifiers

struct RowEditing {
	let remove: () -> Void
	let drag: () -> NSItemProvider
	let dragPreviewTitle: String
}

struct RowDragHandle: View {
	let editing: RowEditing

	var body: some View {
		Image(systemName: "line.3.horizontal")
			.font(.system(size: 12))
			.foregroundStyle(.tertiary)
			.frame(width: 16, height: 24)
			.contentShape(.rect)
			.help("Drag to reorder")
			.accessibilityHidden(true)
			.onDrag(editing.drag) {
                Color.clear
			}
			.transition(.move(edge: .leading).combined(with: .opacity))
	}
}

struct RowRemoveButton: View {
	let title: String
	let editing: RowEditing

	var body: some View {
		Button(action: editing.remove) {
			Image(systemName: "minus.circle.fill")
				.font(.system(size: 14))
				.symbolRenderingMode(.palette)
				.foregroundStyle(.white, .red)
		}
		.buttonStyle(.plain)
		.help("Remove from Playlist")
		.accessibilityLabel("Remove \(title) from Playlist")
		.transition(.move(edge: .trailing).combined(with: .opacity))
	}
}

struct ListReorderDropDelegate: DropDelegate {
	let targetID: MediaPlaylistEntry.ID
	@Binding var items: [MediaPlaylistEntry]
	@Binding var draggedID: MediaPlaylistEntry.ID?

	func validateDrop(info: DropInfo) -> Bool {
		draggedID != nil
	}

	func dropEntered(info: DropInfo) {
		guard let draggedID, draggedID != targetID,
			  let from = items.firstIndex(where: { $0.id == draggedID }),
			  let to = items.firstIndex(where: { $0.id == targetID })
		else { return }
		withAnimation(.snappy(duration: 0.2)) {
			items.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
		}
	}

	func dropUpdated(info: DropInfo) -> DropProposal? {
		DropProposal(operation: .move)
	}

	func performDrop(info: DropInfo) -> Bool {
		draggedID = nil
		return true
	}
}
