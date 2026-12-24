import SwiftUI

struct SonosHandoffInformation: View {
	@Environment(SonosManager.self) private var sonosManager
	@Environment(TidalSwiftAppModel.self) private var appModel
	@Environment(\.openWindow) private var openWindow

	private var description: String? {
		guard sonosManager.isButtonConnected, let group = sonosManager.activeGroup else { return nil }
		return "Press the button on \(group.displayName) to play the open album, playlist or mix. If that’s what is playing, the button pauses and resumes it."
	}

	var body: some View {
		SonosHandoffInformationContent(description: description, showSettings: showSettings)
	}

	private func showSettings() {
		appModel.settingsSelection = .sonos
		#if os(macOS)
		openWindow(id: SettingsView.windowID)
		#else
		appModel.requestsSettingsWindow = true
		#endif
	}
}

struct SonosHandoffInformationContent: View {
	let description: String?
	let showSettings: () -> Void

	var body: some View {
        VStack(alignment: .leading, spacing: Popover.contentSpacing) {
			if let description {
				Text(description)
					.font(.system(size: 11))
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			Button("Sonos Settings…", action: showSettings)
				.controlSize(.small)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

#Preview {
	SonosHandoffInformationContent(description: "Press play on Living Room or in the Sonos app.") {}
		.padding()
}
