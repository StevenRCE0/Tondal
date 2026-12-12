import SwiftUI

struct PanelUnavailable: View {
	let title: String
	var offlineMessage = "Connect to the internet to load this."

	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID

	private var network: NetworkStatus { .shared }

	var body: some View {
		VStack(spacing: Panel.groupSpacing) {
			if network.isConnected {
				Text(title)
					.font(.system(size: 13))
					.foregroundStyle(.secondary)
			} else {
				Image(systemName: "wifi.slash")
					.font(.system(size: 22))
					.foregroundStyle(.tertiary)
				Text("No Internet Connection")
					.font(.system(size: 13, weight: .medium))
				Text(offlineMessage)
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
					.multilineTextAlignment(.center)
					.frame(maxWidth: 260)
				Button("Try Again") {
					viewState.reloadColumn(columnID)
				}
				.buttonStyle(.plain)
				.font(.system(size: 12))
				.foregroundStyle(Color.accentColor)
			}
			if viewState.stack.count > 1 {
				Button("Dismiss") {
					if columnID != nil {
						viewState.removeColumn(columnID)
					} else {
						viewState.pop()
					}
				}
				.buttonStyle(.plain)
				.font(.system(size: 12))
				.foregroundStyle(network.isConnected ? Color.accentColor : .secondary)
			}
		}
		.padding(Column.contentInset)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

struct ReloadsWhenOnline: ViewModifier {
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID

	func body(content: Content) -> some View {
		content
			.onChange(of: NetworkStatus.shared.isConnected) { _, isConnected in
				guard isConnected, viewState.view(id: columnID)?.loadingState == .error else { return }
				viewState.reloadColumn(columnID)
			}
	}
}

extension View {
	func reloadsWhenOnline() -> some View {
		modifier(ReloadsWhenOnline())
	}
}
