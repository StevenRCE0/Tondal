import SwiftUI
import TidalSwiftLib

struct AccountWindowRoot: View {
	@Binding var value: AccountWindowValue?

	@Environment(TidalSwiftAppModel.self) private var appModel
	@Environment(\.dismissWindow) private var dismissWindow
	#if os(macOS)
	@State private var nsWindow: NSWindow?
	#endif

	var body: some View {
		if let value {
			AccountWindow(value: value.canonical)
				.id(value.canonical)
				.onAppear {
					if value != value.canonical {
						self.value = value.canonical
					}
				}
		} else {
			Color.clear
				#if os(macOS)
				.background(WindowReader { nsWindow = $0 })
				#endif
				.onAppear {
					if appModel.openWindows.isEmpty {
						value = appModel.launchWindowValue()
					} else {
						#if os(macOS)
						if let nsWindow {
							nsWindow.close()
						} else {
							dismissWindow()
						}
						#endif
					}
				}
		}
	}
}

struct AccountWindow: View {
	static let windowID = "main"
	static let noAccountID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

	let value: AccountWindowValue

	@Environment(TidalSwiftAppModel.self) private var appModel
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.openWindow) private var openWindow
	#if os(macOS)
	@Environment(\.dismissWindow) private var dismissWindow
	@Environment(\.controlActiveState) private var controlActiveState
	#endif

	@State private var model: (any AccountModel)?
	@State private var window: BrowserWindow?
	@State private var isRegistered = false
	@State private var isDuplicate = false
	#if os(macOS)
	@State private var closeObserver: WindowCloseObserver?
	#endif

	private var accountID: StreamingAccount.ID {
		value.accountID
	}

	private var accountExists: Bool {
		appModel.accounts.account(accountID) != nil
	}

	var body: some View {
		Group {
			if let model, let browser = model.browser, let window {
				AccountWindowContent(browser: browser, window: window, value: value, tidal: model as? TidalAccountModel)
			} else if let model {
				UnsupportedAccountView(model: model)
			} else if !accountExists {
				NoAccountView()
			} else {
				Color.clear
			}
		}
		.navigationTitle(appModel.accounts.account(accountID)?.displayName ?? "Tondal")
		.onAppear(perform: register)
		.onDisappear(perform: unregister)
		#if os(macOS)
		.background(WindowReader { nsWindow in
			observeClosing(of: nsWindow)
		})
		#endif
		.onChange(of: accountExists) { _, exists in
			guard !exists, isRegistered else { return }
			unregister()
			model = nil
			window = nil
			closeWindow()
		}
		.onChange(of: appModel.openWindows) { _, openWindows in
			if !accountExists, !openWindows.isEmpty {
				closeWindow()
			}
		}
		.onChange(of: appModel.requestedWindows, initial: true) { _, _ in
			showRequestedWindows()
		}
		#if os(macOS)
		.onChange(of: appModel.requestsAccountsWindow, initial: true) { _, requested in
			guard requested else { return }
			appModel.requestsAccountsWindow = false
			openWindow(id: AccountsView.windowID)
		}
		#else
		.sheet(isPresented: Binding(
			get: { appModel.requestsAccountsWindow },
			set: { appModel.requestsAccountsWindow = $0 }
		)) {
			AccountsView()
				.environment(appModel)
				.environment(appModel.accounts)
		}
		#endif
		.onChange(of: scenePhase) { _, phase in
			if phase == .active {
				model?.becameActive()
				focus()
			} else {
				appModel.saveState()
			}
		}
		#if os(macOS)
		.onChange(of: controlActiveState, initial: true) { _, state in
			if state == .key {
				focus()
			}
		}
		#endif
	}

	private func register() {
		guard accountExists, !isRegistered else { return }
		if appModel.openAccountIDs.contains(accountID) {
			isDuplicate = true
			closeWindow()
			return
		}
		isRegistered = true
		appModel.windowOpened(value)
		let model = appModel.model(for: accountID)
		self.model = model
		window = model?.browser?.window(value.windowID)
		showRequestedWindows()
	}

	private func showRequestedWindows() {
		guard isRegistered, !appModel.requestedWindows.isEmpty else { return }
		let requested = appModel.requestedWindows
		appModel.requestedWindows = []
		for accountID in requested {
			appModel.showWindow(for: accountID, using: openWindow)
		}
	}

	private func unregister() {
		guard isRegistered else { return }
		isRegistered = false
		appModel.windowClosed(value)
	}

	private func focus() {
		if isRegistered {
			appModel.windowFocused(value)
		}
	}

	#if os(macOS)
	/// A window's views don't always disappear as it closes, so its closing is what tells the app
	private func observeClosing(of nsWindow: NSWindow?) {
		guard let nsWindow, closeObserver?.window !== nsWindow else { return }
		if isDuplicate {
			nsWindow.close()
			return
		}
		closeObserver = WindowCloseObserver(window: nsWindow) {
			unregister()
		}
	}
	#endif

	private func closeWindow() {
		#if os(macOS)
		if let nsWindow = closeObserver?.window {
			nsWindow.close()
		} else {
			dismissWindow()
		}
		#endif
	}
}

#if os(macOS)
private final class WindowCloseObserver {
	weak var window: NSWindow?
	private var token: NSObjectProtocol?

	init(window: NSWindow, onClose: @escaping @MainActor () -> Void) {
		self.window = window
		token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
			MainActor.assumeIsolated {
				onClose()
			}
		}
	}

	isolated deinit {
		if let token {
			NotificationCenter.default.removeObserver(token)
		}
	}
}
#endif

private struct AccountWindowContent: View {
	let browser: AccountBrowser
	let window: BrowserWindow
	let value: AccountWindowValue
	let tidal: TidalAccountModel?

	@Environment(TidalSwiftAppModel.self) private var appModel

	var body: some View {
		ContentView(
			loginInfo: tidal?.loginInfo,
			playlistEditingValues: window.playlistEditingValues,
			viewState: window.viewState,
			sortingState: browser.sortingState,
			player: appModel.player,
			windowValue: value
		)
		.environment(browser)
		.environment(browser.streaming)
		.environment(browser.library)
		.environment(browser.offline)
		.environment(tidal)
		.modifier(TidalAccountDialogs(tidal: tidal))
	}
}

private struct TidalAccountDialogs: ViewModifier {
	let tidal: TidalAccountModel?

	@Environment(TidalSwiftAppModel.self) private var appModel

	func body(content: Content) -> some View {
		if let tidal {
			TidalAccountDialogsContent(content: content, model: tidal)
		} else {
			content
		}
	}
}

private struct TidalAccountDialogsContent<Content: View>: View {
	let content: Content
	@Bindable var model: TidalAccountModel

	@Environment(TidalSwiftAppModel.self) private var appModel

	var body: some View {
		content
		.confirmationDialog(
			"Log Out of \(model.account?.displayName ?? "This Account")?",
			isPresented: $model.confirmsLogout,
			titleVisibility: .visible
		) {
			Button("Log Out", role: .destructive) {
				appModel.removeAccount(model.accountID)
			}
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("This removes the account, its downloads and its settings from this Mac.")
		}
		.confirmationDialog(
			"Remove All Downloads?",
			isPresented: $model.confirmsOfflineRemoval,
			titleVisibility: .visible
		) {
			Button("Remove All Downloads", role: .destructive) {
				model.removeAllOfflineContent()
			}
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("This deletes all of this account's downloaded tracks, albums, playlists and videos from this Mac and stops downloading its favorites.")
		}
		.alert(
			isPresented: Binding(
				get: { model.downloadFolderProblem != nil },
				set: { if !$0 { model.downloadFolderProblem = nil } }
			),
			error: model.downloadFolderProblem
		) { _ in
			Button("OK", role: .cancel) {}
		} message: { problem in
			Text(problem.recoverySuggestion ?? "")
		}
	}
}

private struct UnsupportedAccountView: View {
	let model: any AccountModel

	@Environment(TidalSwiftAppModel.self) private var appModel
	@Environment(\.openWindow) private var openWindow

	var body: some View {
		ContentUnavailableView {
			Label(model.service.descriptor.displayName, systemImage: model.service.descriptor.iconSystemName)
		} description: {
			Text("Tondal can log in to \(model.service.descriptor.displayName), but can't browse or play it yet.")
		} actions: {
			Button("Show Account…", action: showAccount)
		}
		#if os(macOS)
		.frame(minWidth: 480, minHeight: 360)
		#endif
	}

	private func showAccount() {
		appModel.accountsSelection = .account(model.accountID)
		#if os(macOS)
		openWindow(id: AccountsView.windowID)
		#else
		appModel.requestsAccountsWindow = true
		#endif
	}
}

private struct NoAccountView: View {
	@Environment(TidalSwiftAppModel.self) private var appModel
	@Environment(\.openWindow) private var openWindow

	var body: some View {
		#if os(macOS)
		ContentUnavailableView {
			Label("No Account", systemImage: "person.crop.circle.badge.plus")
		} description: {
			Text("Add a streaming account to start listening.")
		} actions: {
			Button("Add Account…", action: showAccounts)
				.buttonStyle(.borderedProminent)
		}
		.frame(minWidth: 480, minHeight: 360)
		.onAppear(perform: showAccounts)
		#else
		AccountsView()
		#endif
	}

	private func showAccounts() {
		appModel.accountsSelection = .add
		#if os(macOS)
		openWindow(id: AccountsView.windowID)
		#endif
	}
}
