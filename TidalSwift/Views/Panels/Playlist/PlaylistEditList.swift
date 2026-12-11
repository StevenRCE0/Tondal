//
//  PlaylistEditList.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib
import UniformTypeIdentifiers

struct PlaylistEditList: View {
	@Binding var items: [PlaylistItem]
	let session: Session

	@State private var draggedId: PlaylistItem.ID?

	var body: some View {
		ScrollView {
			LazyVStack(spacing: 0) {
				ForEach(items) { item in
					PlaylistEditRow(item: item, session: session) {
						remove(item)
					}
					.padding(.horizontal, 6)
					.contentShape(.rect)
					.opacity(draggedId == item.id ? 0.4 : 1)
					.overlay(alignment: .bottom) {
						Divider()
					}
					.onDrag {
						draggedId = item.id
						return NSItemProvider(object: item.id as NSString)
					} preview: {
						PlaylistEditRow(item: item, session: session, remove: {})
							.frame(width: 320)
							.padding(.horizontal, 6)
							.background(.background, in: .rect(cornerRadius: 6))
					}
					.onDrop(
						of: [.text],
						delegate: PlaylistEditDropDelegate(
							target: item,
							items: $items,
							draggedId: $draggedId
						)
					)
					.contextMenu {
						Button("Move to Top") {
							move(item, toTop: true)
						}
						.disabled(items.first?.id == item.id)
						Button("Move to Bottom") {
							move(item, toTop: false)
						}
						.disabled(items.last?.id == item.id)
						Divider()
						Button("Remove from Playlist", role: .destructive) {
							remove(item)
						}
					}
				}
			}
			.padding(.vertical, Column.contentInset)
		}
		.onDrop(of: [.text], isTargeted: nil) { _ in
			draggedId = nil
			return true
		}
		.overlay {
			if items.isEmpty {
				Text("No Tracks")
					.font(.system(size: 13))
					.foregroundStyle(.secondary)
			}
		}
	}
}

extension PlaylistEditList {
	private func remove(_ item: PlaylistItem) {
		withAnimation(.snappy) {
			items.removeAll { $0.id == item.id }
		}
	}

	private func move(_ item: PlaylistItem, toTop: Bool) {
		guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
		withAnimation(.snappy) {
			let moved = items.remove(at: index)
			if toTop {
				items.insert(moved, at: 0)
			} else {
				items.append(moved)
			}
		}
	}
}

struct PlaylistEditDropDelegate: DropDelegate {
	let target: PlaylistItem
	@Binding var items: [PlaylistItem]
	@Binding var draggedId: PlaylistItem.ID?

	func dropEntered(info: DropInfo) {
		guard let draggedId, draggedId != target.id,
			  let from = items.firstIndex(where: { $0.id == draggedId }),
			  let to = items.firstIndex(where: { $0.id == target.id })
		else { return }
		withAnimation(.snappy(duration: 0.2)) {
			items.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
		}
	}

	func dropUpdated(info: DropInfo) -> DropProposal? {
		DropProposal(operation: .move)
	}

	func performDrop(info: DropInfo) -> Bool {
		draggedId = nil
		return true
	}
}

struct PlaylistEditRow: View {
	let item: PlaylistItem
	let session: Session
	let remove: () -> Void

	var body: some View {
		HStack(spacing: Panel.groupSpacing) {
			Image(systemName: "line.3.horizontal")
				.font(.system(size: 12))
				.foregroundStyle(.tertiary)
				.help("Drag to reorder")
				.accessibilityHidden(true)
			cover
			VStack(alignment: .leading, spacing: 1) {
				Text(item.title)
					.font(.system(size: 12))
					.lineLimit(1)
				Text(item.artists.formArtistString())
					.font(.system(size: 11))
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
			Spacer(minLength: 8)
			Text(secondsToHoursMinutesSecondsString(seconds: item.duration))
				.font(.system(size: 12).monospacedDigit())
				.foregroundStyle(.secondary)
				.fixedSize()
			Button(action: remove) {
				Image(systemName: "minus.circle.fill")
					.font(.system(size: 14))
					.symbolRenderingMode(.palette)
					.foregroundStyle(.white, .red)
			}
			.buttonStyle(.plain)
			.help("Remove from Playlist")
			.accessibilityLabel("Remove \(item.title) from Playlist")
		}
		.padding(.vertical, 3)
	}

	@ViewBuilder
	private var cover: some View {
		let url: URL? = switch item {
		case let .track(track): track.getCoverUrl(session: session, resolution: 80)
		case let .video(video): video.imageUrl(session: session, resolution: 160)
		}
		if let url {
			AsyncImage(url: url, maxPixelSize: 80)
				.aspectRatio(contentMode: .fill)
				.frame(width: 30, height: 30)
				.clipped()
				.cornerRadius(Artwork.cornerRadius)
				.accessibilityHidden(true)
		} else {
			Rectangle()
				.fill(Artwork.placeholder)
				.frame(width: 30, height: 30)
				.cornerRadius(Artwork.cornerRadius)
		}
	}
}

extension Array where Element == PlaylistItem {
	var countDescription: String {
		let trackCount = count { $0.track != nil }
		let videoCount = count - trackCount
		var parts: [String] = []
		if trackCount > 0 || videoCount == 0 {
			parts.append(trackCount == 1 ? "1 Track" : "\(trackCount) Tracks")
		}
		if videoCount > 0 {
			parts.append(videoCount == 1 ? "1 Video" : "\(videoCount) Videos")
		}
		return parts.joined(separator: ", ")
	}
}
