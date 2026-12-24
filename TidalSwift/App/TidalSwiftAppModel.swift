//
//  Contains code from TidalSwift by Melvin Gundlach.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import Foundation
import Observation
import OSLog
import SwiftUI
import TidalSwiftLib
import WebKit

private let logger = Logger(category: "TidalSwiftAppModel")

/// What the whole app shares: the accounts, the one player and which windows are open. Each account's own state is in its ``AccountModel``.
@Observable
final class TidalSwiftAppModel {
	let accounts: AccountStore
	let player: Player
	private(set) var models: [StreamingAccount.ID: any AccountModel] = [:]
	/// The main windows, in the order they opened, at most one per account
	private(set) var openWindows: [AccountWindowValue] = []
	/// The main window that was key last, which the menus act on
	private(set) var focusedWindow: AccountWindowValue?
	/// What the Accounts section of Settings shows
	var accountsSelection: AccountsSelection?
	/// Which top-level Settings section is selected
	var settingsSelection: SettingsSelection?
	/// Incremented when any account's audio quality preferences change so SwiftUI views refresh
	private(set) var accountPreferencesVersion = 0
	/// Accounts whose window code without a view asked for, like a widget playing an album, or the windows open when the app quit. An open main window shows them, see ``showWindow(for:using:)``.
	var requestedWindows: [StreamingAccount.ID] = []
	/// Whether to bring up Settings, which a main window does as it notices
	var requestsSettingsWindow = false

	private(set) var offlineAudioQuality: AudioQuality
	private(set) var offlinePreferDolbyAtmos: Bool

	@ObservationIgnored private var didStart = false
	/// The windows open when the app quit, to open again
	@ObservationIgnored private var windowsToRestore: [AccountWindowValue] = []
	@ObservationIgnored private var isTerminating = false
	@ObservationIgnored private var saveTask: Task<Void, Never>?
	/// The saved queue, until the window of the account it belongs to opens
	@ObservationIgnored private var savedQueue: CodablePlaybackInfo?

	init(accounts: AccountStore = AccountStore()) {
		self.accounts = accounts
		let preferDolbyAtmos = UserDefaults.standard.bool(forKey: "preferDolbyAtmos")
		let audioQuality = UserDefaults.standard.string(forKey: "audioQuality").flatMap(AudioQuality.init(rawValue:)) ?? .high
		player = Player(audioQuality: audioQuality, preferDolbyAtmos: preferDolbyAtmos)
		offlineAudioQuality = UserDefaults.standard.string(forKey: "offlineAudioQuality").flatMap(AudioQuality.init(rawValue:)) ?? .high
		offlinePreferDolbyAtmos = UserDefaults.standard.bool(forKey: "offlinePreferDolbyAtmos")
		player.actingContext = { [weak self] in
			self?.actingModel?.playbackContext
		}
		player.playOpenPage = { [weak self] in
			self?.playOpenPage() ?? false
		}
		player.openNowPlaying = { [weak self] track in
			self?.playingBrowser?.viewState?.navigate(to: [.track(track, isNowPlaying: true)])
		}
		player.isOnOpenPage = { [weak self] track in
			self?.openPage?.tracks?.contains { $0.id == track.id } ?? false
		}
		player.onBindAccount = { [weak self] accountID in
			guard let self else { return }
			self.player.setAudioQuality(to: self.audioQuality(for: accountID))
			self.player.setPreferDolbyAtmos(to: self.preferDolbyAtmos(for: accountID))
		}
		#if canImport(AppKit)
		TrackpadBassTrigger.install { [weak player] in
			player?.toggleTrackpadBass()
		}
		#endif
		var restoredAccounts: Set<StreamingAccount.ID> = []
		windowsToRestore = Self.savedWindows()
			.map(\.canonical)
			.filter { accounts.account($0.accountID) != nil && restoredAccounts.insert($0.accountID).inserted }
	}

	// MARK: - Windows

	private static let openWindowsKey = "OpenWindows"

	private static func savedWindows() -> [AccountWindowValue] {
		UserDefaults.standard.data(forKey: openWindowsKey)
			.flatMap { try? JSONDecoder().decode([AccountWindowValue].self, from: $0) } ?? []
	}

	private func saveOpenWindows(_ windows: [AccountWindowValue]) {
		UserDefaults.standard.set(try? JSONEncoder().encode(windows), forKey: Self.openWindowsKey)
	}

	/// The accounts that have a main window
	var openAccountIDs: Set<StreamingAccount.ID> {
		Set(openWindows.map(\.accountID))
	}

	var focusedAccountID: StreamingAccount.ID? {
		focusedWindow?.accountID
	}

	/// What the window the app opens by itself shows: the first window open when the app quit, else a new one of the first account without a window
	func launchWindowValue() -> AccountWindowValue {
		if let saved = windowsToRestore.first(where: { !openWindows.contains($0) }) {
			return saved
		}
		return AccountWindowValue(accountID: defaultAccountID ?? AccountWindow.noAccountID)
	}

	/// Whether the account can get a window, which it can only while it has none, as each account has at most one
	func canOpenWindow(for accountID: StreamingAccount.ID) -> Bool {
		accounts.account(accountID) != nil && !openAccountIDs.contains(accountID)
	}

	/// The one way into an account's window: opens it, or brings it forward if the account has one already
	func showWindow(for accountID: StreamingAccount.ID, using openWindow: OpenWindowAction) {
		guard accounts.account(accountID) != nil else { return }
		openWindow(id: AccountWindow.windowID, value: AccountWindowValue(accountID: accountID))
	}

	/// Shows the account's window from code without a view, through ``showWindow(for:using:)`` in an open main window
	func requestWindow(for accountID: StreamingAccount.ID) {
		if !requestedWindows.contains(accountID) {
			requestedWindows.append(accountID)
		}
	}

	/// The columns of the main window that was key last
	var focusedViewState: ViewState? {
		focusedWindow.flatMap { models[$0.accountID]?.browser?.windows[$0.windowID]?.viewState }
	}

	func windowOpened(_ value: AccountWindowValue) {
		startupIfNeeded()
		if !openWindows.contains(value) {
			openWindows.append(value)
		}
		focusedWindow = value
		model(for: value.accountID)?.activate()
		saveOpenWindows(openWindows)
		restoreOtherWindows()
	}

	/// Opens the other windows open when the app quit, once the system had the chance to restore them itself, which it does unless the Mac is set to close windows when quitting
	private func restoreOtherWindows() {
		guard !windowsToRestore.isEmpty else { return }
		let saved = windowsToRestore
		windowsToRestore = []
		Task {
			try? await Task.sleep(for: .seconds(1))
			for value in saved where canOpenWindow(for: value.accountID) {
				requestWindow(for: value.accountID)
			}
		}
	}



	func windowFocused(_ value: AccountWindowValue) {
		guard openWindows.contains(value) else { return }
		focusedWindow = value
		models[value.accountID]?.browser?.windowBecameActive(value.windowID)
	}

	func windowClosed(_ value: AccountWindowValue) {
		guard let index = openWindows.firstIndex(of: value) else { return }
		openWindows.remove(at: index)
		models[value.accountID]?.browser?.closeWindow(value.windowID, keepsState: true)
		models[value.accountID]?.saveState()
		if focusedWindow == value {
			focusedWindow = openWindows.last
		}
		if !isTerminating {
			saveOpenWindows(openWindows.isEmpty ? [value] : openWindows)
		}
	}

	// MARK: - Accounts

	var focusedModel: (any AccountModel)? {
		focusedAccountID.flatMap { models[$0] }
	}

	/// The model of the main window that was key last, if it is a `Model`
	func focusedModel<Model: AccountModel>(as type: Model.Type) -> Model? {
		focusedModel as? Model
	}

	/// The window state of the account the player plays for
	var playingBrowser: AccountBrowser? {
		player.ownerAccountID.flatMap { models[$0]?.browser }
	}

	/// The account a change of the queue comes from: the key main window's, or the only one open
	private var actingModel: (any AccountModel)? {
		if let focusedWindow, openWindows.contains(focusedWindow) {
			return models[focusedWindow.accountID]
		}
		return openAccountIDs.count == 1 ? openAccountIDs.first.flatMap { models[$0] } : nil
	}

	/// The account a new main window shows when none is asked for: the first one without a window
	var defaultAccountID: StreamingAccount.ID? {
		accounts.accounts.first { !openAccountIDs.contains($0.id) }?.id ?? accounts.accounts.first?.id
	}

	/// The account's model, made the first time it's asked for. Nil if there's no such account or its provider is unknown.
	func model(for id: StreamingAccount.ID) -> (any AccountModel)? {
		if let model = models[id] {
			return model
		}
		guard let account = accounts.account(id), let provider = StreamingProviders.provider(for: account.provider) else {
			return nil
		}
		let model = makeModel(for: account, service: provider.makeService(credentials: accounts.credentials(for: id)))
		models[id] = model
		return model
	}

	private func makeModel(for account: StreamingAccount, service: some StreamingService) -> any AccountModel {
		if let tidal = service as? TidalStreamingService {
			return TidalAccountModel(account: account, service: tidal, appModel: self)
		}
		return ServiceAccountModel(account: account, service: service, appModel: self)
	}

	/// Keeps the account list and the widgets current with what the provider tells about the account
	func didLoadInfo(_ info: MediaAccount, for id: StreamingAccount.ID) {
		accounts.update(id) { account in
			account.displayName = info.displayName
			account.providerUserID = info.id
		}
		publishAccountsToWidgets()
	}

	/// Shows the account in Settings, e.g. to log in to it again or to add a login
	func showAccount(_ id: StreamingAccount.ID) {
		accountsSelection = .account(id)
		settingsSelection = .accounts
		requestsSettingsWindow = true
	}
	

	/// Logs out of the account on this device: removes its downloads, credentials, settings and state
	func removeAccount(_ id: StreamingAccount.ID) {
		player.release(id)
		let account = accounts.account(id)
		let storage = account?.storage
		let model = model(for: id)
		if let model {
			model.deactivate()
			model.service.logout()
		}
		models[id] = nil
		openWindows.removeAll { $0.accountID == id }
		if focusedWindow?.accountID == id {
			focusedWindow = openWindows.last
		}
		saveOpenWindows(openWindows)
		accounts.remove(id)
		if let account, account.usesLegacyStorage {
			StreamingProviders.provider(for: account.provider)?.removeLegacyLogin()
		}
		Task {
			await model?.removeLocalContent()
			storage?.removeAll()
		}
		if accounts.accounts.isEmpty {
			// The logins in the web view belong to the accounts, as do the covers they showed
			WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
			ArtworkCache.shared.clearCache()
		}
		accountsSelection = accounts.accounts.first.map { .account($0.id) } ?? .add
		publishAccountsToWidgets()
	}

	/// Adds an account that just logged in, with its credentials already stored under its ID
	func addAccount(_ account: StreamingAccount) {
		accounts.add(account)
		accountsSelection = .account(account.id)
		settingsSelection = .accounts
		publishAccountsToWidgets()
	}

	// MARK: - Startup and Termination

	func startupIfNeeded() {
		guard !didStart else { return }
		didStart = true
		restorePlaybackSettings()
		startSaveLoop()
		connectWidgets()
		#if canImport(AppKit)
		registerTerminationBehavior()
		registerCloseLastWindowBehavior()
		#endif
	}

	func saveState() {
		for model in models.values {
			model.saveState()
		}
		savePlaybackState(async: false)
	}

	private func startSaveLoop() {
		saveTask = Task { [weak self] in
			while !Task.isCancelled {
				do {
					try await Task.sleep(for: .seconds(10))
				} catch {
					return
				}
				guard let self else { return }
				if self.player.playbackInfo.hasUnsavedChanges || self.player.queueInfo.hasUnsavedChanges {
					self.player.playbackInfo.hasUnsavedChanges = false
					self.player.queueInfo.hasUnsavedChanges = false
					self.savePlaybackState()
				}
			}
		}
	}

	#if canImport(AppKit)
	/// Saves everything before the app quits, however it quits: called by the app delegate and again, harmlessly, at willTerminate
	func prepareForTermination() {
		guard !isTerminating else { return }
		isTerminating = true
		saveTask?.cancel()
		for model in models.values {
			model.browser?.closeModals()
		}
		saveOpenWindows(openWindows)
		saveState()
		player.prepareForTermination()
	}

	private func registerTerminationBehavior() {
		_ = NotificationCenter.default.addObserver(
			forName: NSApplication.willTerminateNotification,
			object: nil,
			queue: .main
		) { [weak self] _ in
			MainActor.assumeIsolated {
				self?.prepareForTermination()
			}
		}
	}

	private func registerCloseLastWindowBehavior() {
		#if compiler(>=6.4)
		if #available(macOS 27, *) {
			_ = NotificationCenter.default.addObserver(of: NSWindow.self, for: .willClose) { [weak self] message in
				self?.quitIfLastWindow(closing: message.window)
			}
			return
		}
		#endif
		_ = NotificationCenter.default.addObserver(
			forName: NSWindow.willCloseNotification,
			object: nil,
			queue: .main
		) { [weak self] notification in
			let closingWindow = notification.object as? NSWindow
			MainActor.assumeIsolated {
				self?.quitIfLastWindow(closing: closingWindow)
			}
		}
	}

	private func quitIfLastWindow(closing closingWindow: NSWindow?) {
		guard !isTerminating else { return }
		let hasOtherVisibleWindow = NSApp.windows.contains { $0.isVisible && $0 !== closingWindow }
		if !hasOtherVisibleWindow {
			NSApp.terminate(nil)
		}
	}
	#endif

	// MARK: - Playback State

	private func restorePlaybackSettings() {
		if let data = StateStore.data(for: .playbackInfo, in: nil),
		   let codablePI = try? JSONDecoder().decode(CodablePlaybackInfo.self, from: data) {
			// In Direct Mode the volume is the device's, unless the player is muted, when the device's may be 0 on purpose.
			// Both are put back first and applied together by syncVolumeRouting, so the device never gets the volume before the mute.
			let isMuted = codablePI.isMuted ?? (codablePI.volume == 0)
			let restoresVolume = !player.audioDeviceManager.usesBitPerfectVolume || isMuted
			player.playbackInfo.restore(volume: restoresVolume ? codablePI.volume : player.playbackInfo.volume, isMuted: isMuted)
			player.playbackInfo.shuffle = codablePI.shuffle
			player.playbackInfo.repeatState = codablePI.repeatState
			player.playbackInfo.pauseAfter = codablePI.pauseAfter
			if !codablePI.queue.isEmpty {
				savedQueue = codablePI
			}
		}
		player.syncVolumeRouting()
	}

	/// Puts the saved queue back once the window of the account it belongs to opens, if the player is still free
	func restoreQueue(for model: any AccountModel) {
		guard let saved = savedQueue, player.ownerAccountID == nil else { return }
		let ownerID = saved.accountID ?? accounts.accounts.first(where: \.usesLegacyStorage)?.id
		guard ownerID == model.accountID else { return }
		savedQueue = nil
		player.bind(to: model.playbackContext)
		player.queueInfo.nonShuffledQueue = saved.nonShuffledQueue.map(\.track)
		player.queueInfo.queue = saved.queue.map(\.track)
		player.queueInfo.history = saved.history.map(\.track)
		player.queueInfo.maxHistoryItems = saved.maxHistoryItems
		player.play(atIndex: saved.currentIndex)
		player.pause()
	}

	private func savePlaybackState(async: Bool = true) {
		if let ownerID = player.ownerAccountID, let storage = accounts.account(ownerID)?.storage {
			UserDefaults.standard.set(player.nextAudioQuality.rawValue, forKey: storage.defaultsKey("audioQuality"))
			UserDefaults.standard.set(player.preferDolbyAtmos, forKey: storage.defaultsKey("preferDolbyAtmos"))
		}
		// Keep the saved queue of an account whose window didn't open yet
		if let savedQueue, player.ownerAccountID == nil {
			var settings = savedQueue
			settings.volume = player.playbackInfo.volume
			settings.isMuted = player.playbackInfo.isMuted
			settings.shuffle = player.playbackInfo.shuffle
			settings.repeatState = player.playbackInfo.repeatState
			settings.pauseAfter = player.playbackInfo.pauseAfter
			write(settings, async: async)
			return
		}
		let codablePI = CodablePlaybackInfo(
			fraction: player.playbackInfo.fraction,
			volume: player.playbackInfo.volume,
			isMuted: player.playbackInfo.isMuted,
			shuffle: player.playbackInfo.shuffle,
			repeatState: player.playbackInfo.repeatState,
			pauseAfter: player.playbackInfo.pauseAfter,
			nonShuffledQueue: player.queueInfo.nonShuffledQueue.map(SavedTrack.init),
			queue: player.queueInfo.queue.map(SavedTrack.init),
			currentIndex: player.queueInfo.currentIndex,
			history: player.queueInfo.history.map(SavedTrack.init),
			maxHistoryItems: player.queueInfo.maxHistoryItems,
			accountID: player.ownerAccountID
		)
		write(codablePI, async: async)
	}

	private func write(_ codablePI: CodablePlaybackInfo, async: Bool) {
		let write: @Sendable () -> Void = {
			StateStore.set(try? JSONEncoder().encode(codablePI), for: .playbackInfo, in: nil)
		}
		if async {
			Task.detached(priority: .utility, operation: write)
		} else {
			write()
		}
	}

	// MARK: - Widgets

	private func connectWidgets() {
		let playbackInfo = player.playbackInfo
		logger.debug("Connecting widgets through \(WidgetBridge.appGroup ?? "no app group", privacy: .public)")
		playbackInfo.onPlayingChange = WidgetBridge.publish(isPlaying:)
		WidgetBridge.publish(isPlaying: playbackInfo.playing)
		publishAccountsToWidgets()
		WidgetBridge.reloadWidgets()
		WidgetBridge.observeControls { [weak self] command in
			self?.perform(command)
		}
	}

	func publishAccountsToWidgets() {
		WidgetBridge.publish(accounts: accounts.accounts)
	}

	private func perform(_ command: WidgetBridge.ControlCommand) {
		logger.debug("Control command: \(command.rawValue, privacy: .public)")
		switch command {
		case .play:
			if !player.playbackInfo.playing {
				player.play()
			}
		case .pause:
			if player.playbackInfo.playing {
				player.pause()
			}
		case .next:
			player.next()
		case .playAlbum:
			if let request = WidgetBridge.takePlayAlbumRequest() {
				playAlbum(id: request.albumID, accountID: request.accountID)
			}
		}
	}

	/// Plays an album a widget asks for, with the account it showed it for, else the one that plays or is in front
	private func playAlbum(id: Int, accountID: StreamingAccount.ID?) {
		guard let accountID = accountID ?? player.ownerAccountID ?? focusedAccountID ?? defaultAccountID,
			  let browser = model(for: accountID)?.browser else {
			return
		}
		requestWindow(for: accountID)
		browser.playAlbum(id: .tidal(.album, id))
	}

	func open(_ url: URL) {
		switch WidgetBridge.Link(url: url) {
		case .tidal(let link):
			(focusedViewState ?? defaultAccountID.flatMap { model(for: $0)?.browser?.viewState })?.open(link)
		case let .playAlbum(id, accountID):
			playAlbum(id: id, accountID: accountID)
		case .command(let command):
			perform(command)
		case nil:
			logger.error("Can't open \(url, privacy: .public)")
		}
	}

	// MARK: - Player

	/// The album, playlist or mix open in the main window that was key last
	private var openPage: TidalSwiftView? {
		focusedViewState?.stack.last { $0.viewType.tier == 2 }
	}

	private func playOpenPage() -> Bool {
		guard let page = openPage else { return false }
		// The queue goes on where it was instead of starting over
		let queueIDs = player.queueInfo.nonShuffledQueue.map(\.id)
		if !queueIDs.isEmpty, page.tracks?.filter(\.isPlayable).map(\.id) == queueIDs {
			return false
		}
		if let album = page.album {
			player.add(album: album, .now)
		} else if let playlist = page.playlist {
			player.add(playlist: playlist, .now)
		} else if let mix = page.mix {
			player.add(mixes: [mix], .now)
		} else {
			return false
		}
		return true
	}

	func togglePlay() {
		player.togglePlay()
	}

	func stop() {
		player.stop()
	}

	func next() {
		player.next()
	}

	func previous() {
		player.previous()
	}

	func increaseVolume() {
		player.increaseVolume()
	}

	func decreaseVolume() {
		player.decreaseVolume()
	}

	func toggleMute() {
		player.toggleMute()
	}

	func toggleShuffle() {
		player.playbackInfo.shuffle.toggle()
	}

	func setRepeatState(_ repeatState: RepeatState) {
		player.playbackInfo.repeatState = repeatState
	}

	func togglePauseAfterCurrentTrack() {
		player.playbackInfo.pauseAfter.toggle()
	}

	func clearQueue() {
		player.clearQueue(leavingCurrent: true)
	}

	func audioQuality(for accountID: StreamingAccount.ID) -> AudioQuality {
		_ = accountPreferencesVersion
		let key = accounts.account(accountID)?.storage.defaultsKey("audioQuality") ?? "audioQuality"
		// Without its own, an account starts with the quality from when there was one for all
		let value = UserDefaults.standard.string(forKey: key) ?? UserDefaults.standard.string(forKey: "audioQuality")
		return value.flatMap(AudioQuality.init(rawValue:)) ?? .high
	}

	func setAudioQuality(_ audioQuality: AudioQuality, for accountID: StreamingAccount.ID) {
		let key = accounts.account(accountID)?.storage.defaultsKey("audioQuality") ?? "audioQuality"
		UserDefaults.standard.set(audioQuality.rawValue, forKey: key)
		accountPreferencesVersion += 1
		if player.ownerAccountID == accountID || player.ownerAccountID == nil {
			player.setAudioQuality(to: audioQuality)
			player.playbackInfo.hasUnsavedChanges = true
		}
	}

	func preferDolbyAtmos(for accountID: StreamingAccount.ID) -> Bool {
		_ = accountPreferencesVersion
		let key = accounts.account(accountID)?.storage.defaultsKey("preferDolbyAtmos") ?? "preferDolbyAtmos"
		return UserDefaults.standard.bool(forKey: UserDefaults.standard.object(forKey: key) == nil ? "preferDolbyAtmos" : key)
	}

	func setPreferDolbyAtmos(_ prefer: Bool, for accountID: StreamingAccount.ID) {
		let key = accounts.account(accountID)?.storage.defaultsKey("preferDolbyAtmos") ?? "preferDolbyAtmos"
		UserDefaults.standard.set(prefer, forKey: key)
		accountPreferencesVersion += 1
		if player.ownerAccountID == accountID || player.ownerAccountID == nil {
			player.setPreferDolbyAtmos(to: prefer)
			player.playbackInfo.hasUnsavedChanges = true
		}
	}

	func setAudioQuality(_ audioQuality: AudioQuality) {
		if let accountID = player.ownerAccountID ?? focusedAccountID {
			setAudioQuality(audioQuality, for: accountID)
		} else {
			player.setAudioQuality(to: audioQuality)
			player.playbackInfo.hasUnsavedChanges = true
		}
	}

	func togglePreferDolbyAtmos() {
		if let accountID = player.ownerAccountID ?? focusedAccountID {
			setPreferDolbyAtmos(!preferDolbyAtmos(for: accountID), for: accountID)
		} else {
			player.setPreferDolbyAtmos(to: !player.preferDolbyAtmos)
			player.playbackInfo.hasUnsavedChanges = true
		}
	}

	/// Download settings apply to every account
	func setOfflineAudioQuality(_ audioQuality: AudioQuality) {
		for model in models.values.compactMap({ $0 as? TidalAccountModel }) {
			model.offline.setAudioQuality(to: audioQuality)
		}
		UserDefaults.standard.set(audioQuality.rawValue, forKey: "offlineAudioQuality")
		offlineAudioQuality = audioQuality
	}

	func toggleOfflinePreferDolbyAtmos() {
		let prefer = !offlinePreferDolbyAtmos
		for model in models.values.compactMap({ $0 as? TidalAccountModel }) {
			model.offline.setPreferDolbyAtmos(to: prefer)
		}
		UserDefaults.standard.set(prefer, forKey: "offlinePreferDolbyAtmos")
		offlinePreferDolbyAtmos = prefer
	}

	var checkUpdateURL: URL? {
		var components = URLComponents(string: "https://tondal.rcex.live")
		if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !version.isEmpty {
			components?.queryItems = [URLQueryItem(name: "checkVersion", value: version)]
		}
		return components?.url
	}
}

/// What the Accounts section of Settings shows on the right
enum AccountsSelection: Hashable {
	case account(StreamingAccount.ID)
	case add
}
