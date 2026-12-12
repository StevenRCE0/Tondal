import SwiftUI
import TidalSwiftLib

struct AlbumInfoColumn: View {
	let album: MediaAlbum
	let tracks: [MediaTrack]
	let width: CGFloat

	@Environment(AccountBrowser.self) private var browser

	@AppStorage("ClassicalInfo") private var showsClassicalInfo = true

	var body: some View {
		VStack(alignment: .leading, spacing: Panel.sectionSpacing) {
			if let coverUrl = browser.artworkURL(album.artwork, size: 1280) {
				ArtworkButton(url: coverUrl, windowTitle: album.title, width: width, accessibilityLabel: "Show cover in new window")
			} else {
				Rectangle()
					.fill(Artwork.placeholder)
					.frame(width: 240, height: 240)
					.cornerRadius(Artwork.cornerRadius)
			}

			metadata

			if browser.supports(.credits) {
				Divider()

				VStack(alignment: .leading, spacing: Panel.itemSpacing) {
					Text("Credits")
						.font(.system(size: 11, weight: .semibold))
						.foregroundStyle(.secondary)

					CreditsView(service: browser.service, album: album)
						.font(.system(size: 12))
				}
			}
		}
	}

	private var metadata: some View {
		VStack(alignment: .leading, spacing: Panel.contentSpacing) {
			HStack(alignment: .top) {
				if let releaseDate = album.releaseDate {
					MetadataItem(label: "Release Date", value: DateFormatter.dateOnly.string(from: releaseDate))
				}
				Spacer()
				if let format = album.formatTitle {
					MetadataItem(label: "Format", value: format, alignment: .trailing)
				}
			}
			HStack(alignment: .top) {
				MetadataItem(label: "Tracks", value: "\(album.trackCount ?? tracks.count)")
				Spacer()
				let duration = album.duration ?? tracks.reduce(0) { $0 + $1.duration }
				MetadataItem(label: "Total Time", value: secondsToHoursMinutesSecondsString(seconds: Int(duration)), alignment: .trailing)
			}
			if tracks.groupedByWork().contains(where: { $0.work != nil }) {
				classicalInfoToggle
			}
		}
		.padding(.top, Metadata.lineSpacing)
	}

	private var classicalInfoToggle: some View {
		VStack(alignment: .leading, spacing: Metadata.lineSpacing) {
			Text("Classical Info")
				.font(.system(size: 11))
				.foregroundStyle(.secondary)
			Toggle(isOn: $showsClassicalInfo) {
				Label(
					showsClassicalInfo ? "Parsed" : "Raw",
					systemImage: showsClassicalInfo ? "bookmark.square.fill" : "bookmark.square"
				)
				.font(.system(size: 12))
				.labelStyle(.headerButton)
				.underline(color: .secondary)
			}
			.toggleStyle(.button)
			.buttonStyle(.plain)
			.help("Group movements under the title of their work")
		}
	}
}
