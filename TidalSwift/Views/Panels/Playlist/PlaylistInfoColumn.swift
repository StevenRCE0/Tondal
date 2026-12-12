import SwiftUI
import TidalSwiftLib

struct PlaylistInfoColumn: View {
	let playlist: MediaPlaylist
	let items: [MediaPlaylistEntry]?
	let width: CGFloat
	var draft: Binding<PlaylistDraft>? = nil
	var isOffline = false
	var onDelete: (() -> Void)? = nil

	@Environment(AccountBrowser.self) private var browser

	var body: some View {
		VStack(alignment: .leading, spacing: Panel.sectionSpacing) {
			artwork

			if let draft {
				PlaylistDetailsFields(draft: draft, playlist: playlist, isOffline: isOffline, showsVisibility: browser.session != nil)
                Divider()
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
		if let imageUrl = browser.artworkURL(playlist.artwork, size: 750) {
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
		let trackCount = shownItems.map { $0.count { $0.item.track != nil } } ?? playlist.trackCount
		let videoCount = shownItems.map { $0.count - trackCount } ?? playlist.videoCount
		let duration = shownItems.map { $0.reduce(0) { $0 + $1.item.duration } } ?? playlist.duration ?? 0
		return VStack(alignment: .leading, spacing: Panel.contentSpacing) {
			if playlist.created != nil || playlist.lastUpdated != nil {
				HStack(alignment: .top) {
					if let created = playlist.created {
						MetadataItem(label: "Created", value: DateFormatter.dateOnly.string(from: created))
					}
					Spacer()
					if let lastUpdated = playlist.lastUpdated {
						MetadataItem(
							label: "Last Updated",
							value: DateFormatter.dateOnly.string(from: lastUpdated),
							alignment: .trailing
						)
					}
				}
			}
			HStack(alignment: .top) {
				MetadataItem(label: videoCount > 0 ? "Tracks & Videos" : "Tracks", value: videoCount > 0 ? "\(trackCount) & \(videoCount)" : "\(trackCount)")
				Spacer()
				MetadataItem(
					label: "Total Time",
					value: secondsToHoursMinutesSecondsString(seconds: Int(duration)),
					alignment: .trailing
				)
			}
			if draft == nil, playlist.isOwnedByUser, browser.session != nil {
				MetadataItem(label: "Visibility", value: playlist.isPublic ? "Public" : "Private")
			}
		}
		.padding(.top, Metadata.lineSpacing)
	}
}
