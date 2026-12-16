import SwiftUI
import TidalSwiftLib

@main
struct TidalSwiftApp: App {
	@State private var appModel = TidalSwiftAppModel()
	#if canImport(AppKit)
	@NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
	#endif

	var body: some Scene {
		WindowGroup("Tondal", id: AccountWindow.windowID, for: AccountWindowValue.self) { $value in
			AccountWindowRoot(value: $value)
				.environment(appModel)
				.environment(appModel.accounts)
				#if canImport(AppKit)
				.onAppear {
					appDelegate.appModel = appModel
				}
				.background(
					WindowAccessor { window in
						appDelegate.reenterFullScreenIfRestored(window)
					}
				)
				#endif
		}
		.commands {
			TidalSwiftCommands(appModel: appModel)
		}
		#if os(macOS)
		.windowStyle(.hiddenTitleBar)
		#endif

		#if os(macOS)
		Window("Settings", id: SettingsView.windowID) {
			SettingsView()
				.environment(appModel)
				.environment(appModel.accounts)
				.environment(appModel.player.sonosManager)
		}
		.defaultLaunchBehavior(.suppressed)
		.restorationBehavior(.disabled)
		.defaultSize(width: 900, height: 580)
		.commandsRemoved()

		WindowGroup("Add to Playlist", id: AddToPlaylistView.windowID, for: AccountWindowValue.self) { $value in
			if let value, let browser = appModel.models[value.accountID]?.browser, let window = browser.windows[value.windowID] {
				AddToPlaylistView(player: appModel.player)
					.appEnvironment(browser, window: window, appModel: appModel)
			}
		}
		.windowStyle(.hiddenTitleBar)
		.defaultSize(width: 980, height: 620)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
		.commandsRemoved()
		#endif
	}
}
