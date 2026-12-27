import Foundation
import Observation
import OSLog

private let logger = Logger(category: "AccountModel")

/// One account while the app runs: its service and what the provider tells about it.
///
/// ``TidalSwiftAppModel`` makes one per account when it's first needed and keeps it while the app runs.
/// A provider with features of its own beyond the service contract, like Tidal's downloads, has a model of its own, ``TidalAccountModel``;
/// every other provider gets a ``ServiceAccountModel``. Code that needs one provider's model asks for it by type,
/// e.g. `appModel.focusedModel(as: TidalAccountModel.self)`, and code that works for every account takes `any AccountModel` or is generic over it.
protocol AccountModel<Service>: AnyObject, Observable {
	associatedtype Service: StreamingService

	var accountID: StreamingAccount.ID { get }
	var service: Service { get }
	/// What the provider tells about the account, once loaded
	var info: MediaAccount? { get }
	/// What the player needs to play the account's tracks
	var playbackContext: PlaybackContext { get }
	/// The state of the account's main window. Nil if its service has no library to browse.
	var browser: AccountBrowser? { get }

	/// Restores the login, then starts what the account's window needs, as it opens
	func activate() async
	/// Stops what ``activate()`` started, as the account is removed
	func deactivate()
	/// The app came to the front
	func becameActive()
	/// Loads ``info`` and keeps the account's name in the account list current
	func loadInfo() async
	/// A login just succeeded: saves it and starts what it unlocks
	func finishLogin() async
	/// Writes changed credentials and state. Called regularly and when the app quits.
	func saveState()
	/// Deletes what the account keeps on this device apart from its credentials and settings, e.g. downloads, as it's removed
	func removeLocalContent() async
}

extension AccountModel {
	var providerID: StreamingProviderID {
		service.providerID
	}

	var isLoggedIn: Bool {
		service.isLoggedIn
	}
}

/// The model of an account of every provider but Tidal: it logs in, keeps the credentials and loads the account's information,
/// and its window is the same as Tidal's, through ``browser``, as far as the service's capabilities go
@Observable
final class ServiceAccountModel<Service: StreamingService>: AccountModel {
	let accountID: StreamingAccount.ID
	let service: Service
	let streaming: StreamingServiceRegistry
	let browser: AccountBrowser?
	private(set) var info: MediaAccount?
	@ObservationIgnored private unowned let appModel: TidalSwiftAppModel
	@ObservationIgnored private let restoration: Task<Void, Never>
	@ObservationIgnored private var isActive = false

	init(account: StreamingAccount, service: Service, appModel: TidalSwiftAppModel) {
		accountID = account.id
		self.service = service
		self.appModel = appModel
		let streaming = StreamingServiceRegistry(services: [service])
		self.streaming = streaming
		restoration = Task {
			_ = await service.restoreSession()
		}
		let accountID = account.id
		browser = service.supports(.library) ? AccountBrowser(
			accountID: accountID,
			service: service,
			streaming: streaming,
			player: appModel.player,
			storage: { [unowned appModel] in
				appModel.accounts.account(accountID)?.storage ?? AccountStorage(accountID: accountID, isLegacy: false)
			}
		) : nil
	}

	var playbackContext: PlaybackContext {
		PlaybackContext(accountID: accountID, session: nil, streaming: streaming, offline: nil)
	}

	func activate() async {
		await restoration.value
		guard !isActive, appModel.accounts.account(accountID) != nil else { return }
		guard service.isLoggedIn else {
			appModel.showAccount(accountID)
			return
		}
		isActive = true
		browser?.activate()
		appModel.restoreQueue(for: self)
		Task {
			await refreshCredentials()
			await loadInfo()
		}
	}

	func deactivate() {
		browser?.deactivate()
	}

	func becameActive() {
		browser?.becameActive()
		Task {
			await refreshCredentials()
		}
	}

	func loadInfo() async {
		do {
			let info = try await service.account()
			self.info = info
			appModel.didLoadInfo(info, for: accountID)
		} catch {
			logger.error("Couldn't load the \(self.service.providerID, privacy: .public) account: \(error.localizedDescription, privacy: .public)")
		}
	}

	func saveState() {
		service.persistSession()
		browser?.saveState()
	}

	func finishLogin() async {
		service.persistSession()
		browser?.library.refresh(force: true)
		await activate()
		Task {
			await loadInfo()
		}
	}

	func removeLocalContent() async {}

	private func refreshCredentials() async {
		do {
			try await service.refreshCredentialsIfNeeded()
			service.persistSession()
		} catch StreamingServiceError.notLoggedIn, StreamingServiceError.invalidCredentials {
			appModel.showAccount(accountID)
		} catch {
			logger.error("Couldn't refresh the \(self.service.providerID, privacy: .public) login: \(error.localizedDescription, privacy: .public)")
		}
	}
}
