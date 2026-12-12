//
//  Contains code from TidalSwift by Melvin Gundlach.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import Foundation
import Observation
import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "TidalAccountModel")

/// Everything of one Tidal account: its service, login and downloads. Its window's state is in ``browser``, as for every provider.
/// The app makes one per account when it's first needed and keeps it while the app runs; the player is shared, see ``TidalSwiftAppModel``.
@Observable
final class TidalAccountModel: AccountModel {
	let accountID: StreamingAccount.ID
	let service: TidalStreamingService
	let streaming: StreamingServiceRegistry
	/// For code that still uses TidalSwiftLib directly
	let session: Session
	let offline: Offline
	let accountBrowser: AccountBrowser
	let loginInfo = LoginInfo()
	@ObservationIgnored private unowned let appModel: TidalSwiftAppModel

	/// What the provider tells about the account, once loaded
	private(set) var info: MediaAccount?
	var confirmsLogout = false
	var confirmsOfflineRemoval = false
	var downloadFolderProblem: DownloadFolder.Problem?

	@ObservationIgnored private var isActive = false
	@ObservationIgnored private var sessionRefreshTask: Task<Void, Never>?

	var browser: AccountBrowser? {
		accountBrowser
	}

	var library: LibraryState {
		accountBrowser.library
	}


	var account: StreamingAccount? {
		appModel.accounts.account(accountID)
	}

	var storage: AccountStorage {
		account?.storage ?? AccountStorage(accountID: accountID, isLegacy: false)
	}

	var player: Player {
		appModel.player
	}

	var playbackContext: PlaybackContext {
		accountBrowser.playbackContext
	}

	init(account: StreamingAccount, service: TidalStreamingService, appModel: TidalSwiftAppModel) {
		accountID = account.id
		self.service = service
		self.appModel = appModel
		streaming = StreamingServiceRegistry(services: [service])
		session = service.session
		let offline = Offline(session: session, downloadStatus: session.helpers.downloadStatus, storage: account.storage)
		self.offline = offline
		let accountID = account.id
		accountBrowser = AccountBrowser(
			accountID: accountID,
			service: service,
			streaming: streaming,
			session: session,
			offline: offline,
			player: appModel.player,
			storage: { [unowned appModel] in
				appModel.accounts.account(accountID)?.storage ?? AccountStorage(accountID: accountID, isLegacy: false)
			}
		)

		let loggedIn = session.loadSession()
		loginInfo.loginKinds = loggedIn ? session.loginKinds : []
	}

	/// Starts what the account's window needs: restores its state, refreshes the login and the library, and syncs downloads
	func activate() {
		guard !isActive else { return }
		isActive = true

		let loggedIn = !session.loginKinds.isEmpty
		if !loggedIn {
			appModel.showAccount(accountID)
		}
		if loggedIn {
			accountBrowser.activate()
			Task {
				await refreshSessionIfNeeded(populateVariables: true)
			}
		}
		appModel.restoreQueue(for: self)

		startSessionRefreshLoop()

		Task {
			try? await Task.sleep(for: .seconds(3))
			await offline.syncAllOfflinePlaylists()
		}
	}

	func removeLocalContent() async {
		await offline.removeAllAndWait()
	}

	/// Stops the loops, after the account was removed
	func deactivate() {
		sessionRefreshTask?.cancel()
		accountBrowser.deactivate()
	}

	func becameActive() {
		guard isActive else { return }
		Task {
			await refreshSessionIfNeeded()
			accountBrowser.becameActive()
		}
	}

	// MARK: - Login

	func refreshSessionIfNeeded(populateVariables: Bool = false) async {
		guard !session.loginKinds.isEmpty else { return }
		do {
			try await session.refreshAccessTokenIfNeeded()
			if populateVariables {
				try await session.populateVariablesForAccessToken()
			}
			session.saveConfig()
			loginInfo.loginKinds = session.loginKinds
			if populateVariables {
				await loadInfo()
			}
		} catch SessionError.network(let underlying) {
			logger.error("Couldn't reach Tidal while refreshing session: \(underlying)")
		} catch SessionError.notLoggedIn, SessionError.invalidCredentials {
			loginInfo.loginKinds = session.loginKinds
			if session.loginKinds.isEmpty {
				appModel.showAccount(accountID)
			}
		} catch {
			logger.error("Session refresh failed: \(error)")
		}
	}

	/// Loads what the provider tells about the account, and keeps its name in the account list current
	func loadInfo() async {
		do {
			let info = try await service.account()
			self.info = info
			appModel.didLoadInfo(info, for: accountID)
		} catch {
			logger.error("Couldn't load the account: \(error.localizedDescription, privacy: .public)")
		}
	}

	/// Gets a new access token for one of the logins now, instead of when it expires
	func refreshLogin(_ kind: LoginKind) async throws {
		try await session.refreshAccessToken(of: kind)
		session.saveConfig()
		loginInfo.loginKinds = session.loginKinds
	}

	private func startSessionRefreshLoop() {
		sessionRefreshTask?.cancel()
		sessionRefreshTask = Task { [weak self] in
			while !Task.isCancelled {
				try? await Task.sleep(for: .seconds(30 * 60))
				guard !Task.isCancelled else { return }
				await self?.refreshSessionIfNeeded()
			}
		}
	}

	/// Opens the account in the Accounts window with the login for `kind` started, e.g. Hi-Res next to Dolby Atmos
	func addLogin(_ kind: LoginKind) {
		loginInfo.addingKind = kind
		appModel.showAccount(accountID)
	}
	
	/// Saves a login that just succeeded and loads what it unlocks
	func finishLogin() {
		let wasLoggedOut = loginInfo.loginKinds.isEmpty
		session.saveConfig()
		loginInfo.loginKinds = session.loginKinds
		library.refresh(force: true)
		if wasLoggedOut {
			accountBrowser.activate()
			accountBrowser.viewState?.push(view: TidalSwiftView(viewType: .libraryTracks))
			Task {
				await refreshSessionIfNeeded(populateVariables: true)
			}
		}
	}

	func saveState() {
		for service in streaming.services {
			service.persistSession()
		}
		guard isActive else { return }
		accountBrowser.saveState()
	}

	func closeModals() {
		accountBrowser.closeModals()
	}

	func playAlbum(id: Int) {
		accountBrowser.playAlbum(id: .tidal(.album, id))
	}

	// MARK: - Downloads

	#if canImport(AppKit)
	func chooseDownloadFolder() {
		let panel = NSOpenPanel()
		panel.canChooseFiles = false
		panel.canChooseDirectories = true
		panel.canCreateDirectories = true
		panel.allowsMultipleSelection = false
		panel.prompt = "Move Downloads Here"
		panel.message = "Choose an empty folder or one that already holds Tondal downloads."
		panel.directoryURL = offline.folderURL.deletingLastPathComponent()
		guard panel.runModal() == .OK, let url = panel.url else { return }
		moveDownloads(to: url)
	}

	func showDownloadFolder() {
		NSWorkspace.shared.activateFileViewerSelecting([offline.folderURL])
	}
	#endif

	func moveDownloads(to url: URL) {
		Task {
			do throws(DownloadFolder.Problem) {
				try await offline.moveFolder(to: url)
			} catch {
				downloadFolderProblem = error
			}
		}
	}

	func removeAllOfflineContent() {
		Task {
			offline.removeAll()
			accountBrowser.allViewStates.forEach { $0.clearEverything() }
			ArtworkCache.shared.clearCache()
		}
	}
}
