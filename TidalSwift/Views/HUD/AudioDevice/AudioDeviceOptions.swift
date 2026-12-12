import SwiftUI

struct AudioDeviceOptions: View {
	@Environment(AudioDeviceManager.self) private var audioDeviceManager

	var body: some View {
		@Bindable var audioDeviceManager = audioDeviceManager

		return VStack(alignment: .leading, spacing: Popover.contentSpacing) {
			AudioDeviceColumnHeader(title: "Options")

			Toggle(
				"Direct Mode (Match Sample Rate & Bit Depth)",
				isOn: $audioDeviceManager.isDirectModeEnabled
			)
			#if canImport(AppKit)
				.toggleStyle(.checkbox)
			#endif
			.controlSize(.small)

			Toggle(
				"Exclusive (Hog) Mode",
				isOn: $audioDeviceManager.isExclusiveModeEnabled
			)
			#if canImport(AppKit)
				.toggleStyle(.checkbox)
			#endif
			.controlSize(.small)
			.disabled(!audioDeviceManager.isDirectModeEnabled)

			#if canImport(AppKit)
			if TrackpadBassSettings.shared.isActive {
				trackpadBassStrength
			}
			#endif

			Divider()

			VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
				HStack(spacing: Inline.spacing) {
					Circle()
						.fill(statusColor(for: audioDeviceManager))
						.frame(width: 6, height: 6)
					Text(statusText(for: audioDeviceManager))
						.font(.system(size: 11))
						.foregroundStyle(.secondary)
				}

				if audioDeviceManager.isHogModeActive,
				   let halFormat = audioDeviceManager.activeHALFormatDescription {
					Text(halFormat)
						.font(.system(size: 10).monospacedDigit())
						.foregroundStyle(.tertiary)
						.padding(.leading, Popover.indent)
				} else if let error = audioDeviceManager.exclusiveModeError {
					Text(error)
						.font(.system(size: 10))
						.foregroundStyle(.tertiary)
						.padding(.leading, Popover.indent)
				}
			}

			Spacer(minLength: 0)
		}
		.padding(Popover.padding)
	}

	#if canImport(AppKit)
	private var trackpadBassStrength: some View {
		@Bindable var settings = TrackpadBassSettings.shared

		return VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
			HStack {
				Text("Trackpad Bass")
				Spacer()
				Text(settings.strength, format: .percent.precision(.fractionLength(0)))
					.monospacedDigit()
					.foregroundStyle(.secondary)
			}
			.font(.system(size: 11))
			Slider(value: $settings.strength, in: 0.25...2)
				.controlSize(.small)
		}
	}
	#endif

	private func statusColor(for manager: AudioDeviceManager) -> Color {
		if manager.isDirectModeEnabled && manager.isHogModeActive {
			return .green
		} else if manager.isDirectModeEnabled {
			return .orange
		} else {
			return .secondary
		}
	}

	private func statusText(for manager: AudioDeviceManager) -> String {
		if manager.isDirectModeEnabled && manager.isHogModeActive {
			return manager.isIntegerModeActive
				? "Exclusive HAL · Integer Mode"
				: "Exclusive HAL active"
		} else if manager.isDirectModeEnabled && manager.isExclusiveModeEnabled {
			return manager.exclusiveModeError != nil
				? "Sample rate matching (exclusive unavailable)"
				: "Exclusive HAL armed"
		} else if manager.isDirectModeEnabled {
			return "Sample rate matching active"
		} else {
			return "System mixer output"
		}
	}
}
