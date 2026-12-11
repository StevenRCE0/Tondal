//
//  PlaylistDetailsFields.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct PlaylistDetailsFields: View {
	@Binding var draft: PlaylistDraft
	let playlist: Playlist
	let isOffline: Bool
	
	var body: some View {
		VStack(alignment: .leading, spacing: Panel.groupSpacing) {
			VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
				fieldLabel("Title")
				TextField("Title", text: $draft.title)
					.textFieldStyle(.roundedBorder)
					.labelsHidden()
				if draft.trimmedTitle.isEmpty {
					Text("A playlist needs a title")
						.font(.system(size: 11))
						.foregroundStyle(.red)
				}
			}
			VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
				fieldLabel("Description")
				TextField("Optional", text: $draft.description, axis: .vertical)
					.lineLimit(3...8)
					.textFieldStyle(.roundedBorder)
					.labelsHidden()
			}
			Toggle("Public", isOn: $draft.isPublic)
				.toggleStyle(.checkbox)
				.font(.system(size: 12))
				.help("Anyone with the link can find and play a public playlist")
			if isOffline && draft.renames(playlist) {
				Text("Renaming removes the playlist's download. Download it again afterwards to keep it offline.")
					.font(.system(size: 11))
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
	}
	
	private func fieldLabel(_ text: String) -> some View {
		Text(text)
			.font(.system(size: 11))
			.foregroundStyle(.secondary)
	}
}
