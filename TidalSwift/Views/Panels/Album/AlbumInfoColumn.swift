//
//  AlbumInfoColumn.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct AlbumInfoColumn: View {
	let album: Album
	let tracks: [Track]
	let width: CGFloat
	let session: Session

	@AppStorage("ClassicalInfo") private var showsClassicalInfo = true

	var body: some View {
		VStack(alignment: .leading, spacing: Panel.sectionSpacing) {
			if let coverUrl = album.getCoverUrl(session: session, resolution: 1280) {
				ArtworkButton(url: coverUrl, windowTitle: album.title, width: width, accessibilityLabel: "Show cover in new window")
			} else {
				Rectangle()
					.fill(Artwork.placeholder)
					.frame(width: 240, height: 240)
					.cornerRadius(Artwork.cornerRadius)
			}

			metadata

			Divider()

			VStack(alignment: .leading, spacing: Panel.itemSpacing) {
				Text("Credits")
					.font(.system(size: 11, weight: .semibold))
					.foregroundStyle(.secondary)

				CreditsView(session: session, album: album)
					.font(.system(size: 12))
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
				MetadataItem(label: "Format", value: album.audioFormats.first?.fullTitle ?? "Lossless", alignment: .trailing)
			}
			HStack(alignment: .top) {
				if let numberOfTracks = album.numberOfTracks {
					MetadataItem(label: "Tracks", value: "\(numberOfTracks)")
				}
				Spacer()
				if let duration = album.duration {
					MetadataItem(label: "Total Time", value: secondsToHoursMinutesSecondsString(seconds: duration), alignment: .trailing)
				}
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
