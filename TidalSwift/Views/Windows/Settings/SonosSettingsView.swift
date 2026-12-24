import SwiftUI

struct SonosSettingsView: View {
	@Environment(SonosManager.self) private var sonosManager
	@State private var learningGroup: SonosGroupTarget?

	var body: some View {
		@Bindable var sonosManager = sonosManager

		Form {
			Section {
				Toggle("Enable Sonos Playback", isOn: $sonosManager.isEnabled)
			} header: {
				Text("Sonos Support")
			} footer: {
				Text("When enabled, Tondal discovers Sonos speakers on your local network and lists active Sonos groups in the audio device menu.")
			}

			if sonosManager.isEnabled {
				Section("Handoff") {
					Toggle(isOn: $sonosManager.startsFromSpeakers) {
						Text("Handoff to Sonos")
						Text("Press play on a speaker to move the music there. If nothing is playing, the open album or playlist starts.")
					}
					Toggle(isOn: $sonosManager.buttonPlaysOpenPage) {
						Text("Cassette Player Mode")
						Text("The speaker’s button always plays the album or playlist you have open, and pauses it.")
					}
					.disabled(!sonosManager.startsFromSpeakers)
				}

				Section("Discovery") {
					HStack {
						Button("Scan for Speakers") {
							sonosManager.startDiscovery()
						}
						.disabled(sonosManager.isDiscovering)

						Spacer()

						if sonosManager.isDiscovering {
							ProgressView()
								.controlSize(.small)
						} else if let date = sonosManager.lastDiscoveryDate {
							Text("Last scanned \(date.formatted(date: .omitted, time: .shortened))")
								.font(.caption)
								.foregroundStyle(.secondary)
						}
					}

					if let error = sonosManager.lastError {
						Text(error)
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}

				Section("Groups") {
					if sonosManager.groups.isEmpty {
						Text(sonosManager.isDiscovering ? "Searching your local network…" : "No Sonos groups discovered yet.")
							.foregroundStyle(.secondary)
					} else {
						ForEach(sonosManager.groups) { group in
							HStack(spacing: ListRow.iconSpacing) {
								Image(systemName: group.iconName)
									.foregroundStyle(.secondary)
									.frame(width: 20)
								VStack(alignment: .leading, spacing: 2) {
									Text(group.displayName)
									Text(group.modelSummary)
										.font(.caption)
										.foregroundStyle(.secondary)
								}
								Spacer()
								Text(group.coordinatorIP)
									.font(.caption.monospacedDigit())
									.foregroundStyle(.tertiary)
								if sonosManager.startsFromSpeakers {
									Button("Learn Play Button…") {
										learningGroup = group
									}
								}
							}
						}
					}
				}
			}
		}
		.formStyle(.grouped)
		.sheet(item: $learningGroup) { group in
			SonosButtonLearningView(group: group)
		}
	}
}
