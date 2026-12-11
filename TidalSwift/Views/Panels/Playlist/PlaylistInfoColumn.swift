//
//  PlaylistInfoColumn.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct PlaylistInfoColumn: View {
	let playlist: Playlist
	let items: [PlaylistItem]?
	let width: CGFloat
	let session: Session
	var draft: Binding<PlaylistDraft>? = nil
	var isOffline = false
	var onDelete: (() -> Void)? = nil

	var body: some View {
		VStack(alignment: .leading, spacing: Panel.sectionSpacing) {
			artwork

			if let draft {
				PlaylistDetailsFields(draft: draft, playlist: playlist, isOffline: isOffline)
			} else if let description = playlist.description, !description.isEmpty {
				Text(description)
					.font(.system(size: 12))
					.textSelection(.enabled)
					.fixedSize(horizontal: false, vertical: true)
			}

			metadataGrid

			if draft != nil, let onDelete {
				Divider()
				Button(role: .destructive, action: onDelete) {
					Label("Delete Playlist…", systemImage: "trash")
						.font(.system(size: 12))
						.labelStyle(.headerButton)
				}
				.buttonStyle(.plain)
				.foregroundStyle(.red)
			}
		}
	}

	@ViewBuilder
	private var artwork: some View {
		if let imageUrl = playlist.imageUrl(session: session, resolution: 750) {
			ArtworkButton(url: imageUrl, windowTitle: playlist.title, width: width, accessibilityLabel: "Show image in new window")
		} else {
			Rectangle()
				.fill(Artwork.placeholder)
				.frame(width: width, height: width)
				.cornerRadius(Artwork.cornerRadius)
				.overlay {
					Image(systemName: "music.note.list")
						.font(.system(size: 32))
						.foregroundStyle(.tertiary)
				}
		}
	}

	private var metadataGrid: some View {
		let shownItems = draft?.wrappedValue.items ?? items
		let trackCount = shownItems.map { $0.count { $0.track != nil } } ?? playlist.numberOfTracks
		let videoCount = shownItems.map { $0.count - trackCount } ?? playlist.numberOfVideos
		let duration = shownItems.map { $0.reduce(0) { $0 + $1.duration } } ?? playlist.duration
		return VStack(alignment: .leading, spacing: Panel.contentSpacing) {
			HStack(alignment: .top) {
				MetadataItem(label: "Created", value: DateFormatter.dateOnly.string(from: playlist.created))
				Spacer()
				MetadataItem(
					label: "Last Updated",
					value: DateFormatter.dateOnly.string(from: playlist.lastUpdated),
					alignment: .trailing
				)
			}
			HStack(alignment: .top) {
				MetadataItem(label: videoCount > 0 ? "Tracks & Videos" : "Tracks", value: videoCount > 0 ? "\(trackCount) & \(videoCount)" : "\(trackCount)")
				Spacer()
				MetadataItem(
					label: "Total Time",
					value: secondsToHoursMinutesSecondsString(seconds: duration),
					alignment: .trailing
				)
			}
			if draft == nil, playlist.creator.id == session.userId {
				MetadataItem(label: "Visibility", value: playlist.publicPlaylist ? "Public" : "Private")
			}
		}
		.padding(.top, Metadata.lineSpacing)
	}
}
