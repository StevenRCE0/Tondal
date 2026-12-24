import SwiftUI

struct AudioDeviceList: View {
	@Environment(AudioDeviceManager.self) private var audioDeviceManager
	@Environment(SonosManager.self) private var sonosManager

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: Popover.sectionSpacing) {
				AudioDeviceColumnHeader(title: "Audio Devices")
				VStack(spacing: 3) {
					ForEach(audioDeviceManager.outputDevices) { device in
						let isActive =
							sonosManager.activeGroup == nil
							&& audioDeviceManager.activeDevice?.uid == device.uid
						Button {
							if sonosManager.selectedGroupID != nil {
								sonosManager.clearSelection()
							}
							audioDeviceManager.select(device: device)
						} label: {
							HStack(spacing: Popover.itemSpacing) {
								Image(systemName: device.iconName)
									.font(.system(size: 12))
									.foregroundStyle(
										isActive ? .primary : .secondary
									)
									.frame(width: 16, alignment: .center)
								Text(device.name)
									.font(
										.system(
											size: 12,
											weight: isActive
												? .medium : .regular
										)
									)
									.lineLimit(1)
								Spacer(minLength: 4)
								if isActive {
									Image(systemName: "checkmark.circle.fill")
										.font(.system(size: 12))
										.foregroundStyle(Color.accentColor)
								}
							}
							.padding(.horizontal, ListRow.horizontalPadding)
							.padding(.vertical, ListRow.verticalPadding)
							.background(
								RoundedRectangle(
									cornerRadius: ListRow.cornerRadius,
									style: .continuous
								)
								.fill(
									isActive
										? Hover.activeFill
										: Color.clear
								)
							)
							.contentShape(.rect)
						}
						.buttonStyle(.plain)
					}
				}

				if sonosManager.isEnabled {
					Divider()

					HStack(spacing: Inline.spacing) {
						AudioDeviceColumnHeader(title: "Sonos")
						Spacer(minLength: 4)
						if sonosManager.isDiscovering {
							ProgressView()
								.controlSize(.mini)
						} else {
							Button("Refresh Sonos Speakers", systemImage: "arrow.clockwise") {
								sonosManager.startDiscovery()
							}
							.labelStyle(.iconOnly)
							.buttonStyle(.plain)
							.font(.system(size: 11))
							.foregroundStyle(.secondary)
						}
					}

					if sonosManager.groups.isEmpty {
						Text(sonosManager.isDiscovering ? "Searching…" : "No speakers found")
							.font(.system(size: 11))
							.foregroundStyle(.tertiary)
							.padding(.horizontal, ListRow.horizontalPadding)
					} else {
						VStack(spacing: 3) {
							ForEach(sonosManager.groups) { group in
								let isActive = sonosManager.selectedGroupID == group.id
								Button {
									sonosManager.select(group: group)
								} label: {
									HStack(spacing: Popover.itemSpacing) {
										Image(systemName: group.iconName)
											.font(.system(size: 12))
											.foregroundStyle(isActive ? .primary : .secondary)
											.frame(width: 16, alignment: .center)
										VStack(alignment: .leading, spacing: Metadata.lineSpacing) {
											Text(group.displayName)
												.font(.system(size: 12, weight: isActive ? .medium : .regular))
											if let activity = sonosManager.activities[group.id] {
												Text(activity.label)
													.font(.system(size: 10))
													.foregroundStyle(.secondary)
											}
										}
										.lineLimit(1)
										Spacer(minLength: 4)
										if isActive {
											Image(systemName: "checkmark.circle.fill")
												.font(.system(size: 12))
												.foregroundStyle(Color.accentColor)
										}
									}
									.padding(.horizontal, ListRow.horizontalPadding)
									.padding(.vertical, ListRow.verticalPadding)
									.background(
										RoundedRectangle(
											cornerRadius: ListRow.cornerRadius,
											style: .continuous
										)
										.fill(isActive ? Hover.activeFill : Color.clear)
									)
									.contentShape(.rect)
								}
								.buttonStyle(.plain)
							}
						}
					}
				}
			}
			.padding(Popover.padding)
		}
		.task {
			await sonosManager.watchActivities()
		}
	}
}
