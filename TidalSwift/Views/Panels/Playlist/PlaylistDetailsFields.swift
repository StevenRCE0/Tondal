import SwiftUI

struct PlaylistDetailsFields: View {
	@Binding var draft: PlaylistDraft
	var playlist: MediaPlaylist? = nil
	var isOffline = false
	var focusesTitle = false
	var showsVisibility = true

	@FocusState private var isTitleFocused: Bool
	
	var body: some View {
		VStack(alignment: .leading, spacing: Panel.groupSpacing) {
			VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
				fieldLabel("Title")
				TextField("Title", text: $draft.title)
                    .textFieldStyle(.squareBorder)
					.labelsHidden()
					.focused($isTitleFocused)
				if playlist != nil, draft.trimmedTitle.isEmpty {
					Text("A playlist needs a title")
						.font(.system(size: 11))
						.foregroundStyle(.red)
				}
			}
			VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
				fieldLabel("Description")
				TextField("Optional", text: $draft.description, axis: .vertical)
					.lineLimit(3...8)
                    .textFieldStyle(.squareBorder)
					.labelsHidden()
			}
            if showsVisibility {
                VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
                    fieldLabel("Visibility")
                    Toggle("Public", isOn: $draft.isPublic)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                        .help("Anyone with the link can find and play a public playlist")
                }
            }
			if isOffline, let playlist, draft.renames(playlist) {
				Text("Renaming removes the playlist's download. Download it again afterwards to keep it offline.")
					.font(.system(size: 11))
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
		.onAppear {
			if focusesTitle {
				isTitleFocused = true
			}
		}
	}
	
	private func fieldLabel(_ text: String) -> some View {
		Text(text)
			.font(.system(size: 11))
			.foregroundStyle(.secondary)
	}
}
