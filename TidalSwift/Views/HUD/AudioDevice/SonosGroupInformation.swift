import SwiftUI

struct SonosGroupInformation: View {
	let group: SonosGroupTarget

	@Environment(SonosManager.self) private var sonosManager

	private var status: String {
		switch sonosManager.transportStatus {
		case "Idle", "In use by another app":
			sonosManager.activities[group.id]?.label ?? sonosManager.transportStatus
		default:
			sonosManager.transportStatus
		}
	}

	private var statusColor: Color {
		switch status {
		case let status where status.hasPrefix("Playing"): .green
		case let status where status.hasPrefix("Buffering"): .orange
		case let status where status.hasPrefix("Error"): .red
		default: .secondary
		}
	}

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: Popover.contentSpacing) {
				AudioDeviceColumnHeader(title: "Group")

				MetadataItem(
					label: group.rooms.count == 1 ? "1 Room" : "\(group.rooms.count) Rooms",
					value: group.displayName
				)

				VStack(alignment: .leading, spacing: Popover.contentSpacing) {
					ForEach(group.rooms) { room in
						roomRow(room)
					}
				}

				Divider()

				HStack(spacing: Inline.spacing) {
					Circle()
						.fill(statusColor)
						.frame(width: 6, height: 6)
					Text(status)
						.font(.system(size: 11))
						.lineLimit(2)
						.foregroundStyle(.secondary)
				}

				SonosHandoffInformation()
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(Popover.padding)
		}
	}

	private func roomRow(_ room: SonosRoomInfo) -> some View {
		VStack(alignment: .leading, spacing: Metadata.lineSpacing) {
			roomLabel(room)
			volumeSlider(for: room)
		}
	}

	private func volumeSlider(for room: SonosRoomInfo) -> some View {
		let volume = sonosManager.roomVolumes[room.id]

		return HStack(spacing: Popover.itemSpacing) {
			Slider(
				value: Binding(
					get: { sonosManager.roomVolumes[room.id] ?? 0 },
					set: { sonosManager.setVolume($0, for: room) }
				),
				in: 0...1
			) {
				Text("\(room.name) Volume")
			}
			.labelsHidden()
			.controlSize(.small)
			.tint(.secondary)
			Text(volume.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
				.font(.system(size: 10).monospacedDigit())
				.foregroundStyle(.secondary)
				.frame(width: 32, alignment: .trailing)
		}
		.padding(.leading, 16 + Popover.itemSpacing)
		.disabled(volume == nil)
	}

	private func roomLabel(_ room: SonosRoomInfo) -> some View {
		HStack(spacing: Popover.itemSpacing) {
			Image(systemName: room.iconName)
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.frame(width: 16, alignment: .center)
			VStack(alignment: .leading, spacing: Metadata.lineSpacing) {
				Text(room.name)
					.font(.system(size: 12))
				if !room.model.isEmpty {
					Text(room.model)
						.font(.system(size: 10))
						.foregroundStyle(.secondary)
				}
			}
			.lineLimit(1)
			Spacer(minLength: 4)
			if group.rooms.count > 1, room.id == group.coordinator?.id {
				Text("Coordinator")
					.font(.system(size: 10))
					.foregroundStyle(.tertiary)
			}
		}
	}
}
