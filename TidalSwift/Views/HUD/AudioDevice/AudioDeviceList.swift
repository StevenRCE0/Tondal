//
//  AudioDeviceList.swift
//  TidalSwift
//

import SwiftUI

struct AudioDeviceList: View {
	@Environment(AudioDeviceManager.self) private var audioDeviceManager

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: Popover.sectionSpacing) {
				AudioDeviceColumnHeader(title: "Audio Devices")
				VStack(spacing: 3) {
					ForEach(audioDeviceManager.outputDevices) { device in
						let isActive =
							audioDeviceManager.activeDevice?.uid == device.uid
						Button {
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
			}
			.padding(Popover.padding)
		}
	}
}
