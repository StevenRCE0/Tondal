import SwiftUI

struct SonosSettingsView: View {
	@Environment(SonosManager.self) private var sonosManager

	var body: some View {
		@Bindable var sonosManager = sonosManager

		Form {
			Section {
				Toggle("Enable Sonos Playback", isOn: $sonosManager.isEnabled)
			} header: {
				HStack(spacing: Inline.spacing) {
					Text("Sonos Support")
					ExperimentalBadge()
				}
			} footer: {
				Text("When enabled, Tondal discovers Sonos speakers on your local network and lists active Sonos groups in the audio device menu.")
			}

			if sonosManager.isEnabled {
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
							}
						}
					}
				}
			}
		}
		.formStyle(.grouped)
	}
}

struct ExperimentalBadge: View {
	var body: some View {
		Text("Experimental")
			.font(.caption2.weight(.medium))
			.foregroundStyle(.secondary)
			.padding(.horizontal, 6)
			.padding(.vertical, 2)
			.background(.quaternary, in: Capsule())
	}
}
