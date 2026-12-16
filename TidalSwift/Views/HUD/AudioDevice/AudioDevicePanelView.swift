import SwiftUI

struct AudioDevicePanelView: View {
	let player: Player
	@Environment(SonosManager.self) private var sonosManager

	private var panelBackground: Color {
		#if canImport(AppKit)
			Color(nsColor: .windowBackgroundColor)
		#else
			Color(.systemBackground)
		#endif
	}

	var body: some View {
		HStack(alignment: .top, spacing: 0) {
			AudioDeviceList()
				.frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

			Divider()

			AudioDeviceSpecification(player: player)
				.frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

			Divider()

			Group {
				if let sonosGroup = sonosManager.activeGroup {
					SonosGroupInformation(group: sonosGroup)
				} else {
					AudioDeviceOptions()
				}
			}
			.frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		}
		.frame(maxHeight: .infinity)
		.background(panelBackground)
	}
}

struct AudioDeviceColumnHeader: View {
	let title: String

	var body: some View {
		Text(title)
			.font(.system(size: 11, weight: .semibold))
			.foregroundStyle(.secondary)
			.textCase(.uppercase)
	}
}
