import Foundation
import Observation
import OSLog

private let logger = Logger(category: "AccountStore")

/// The accounts the user added. Their list lives in `Accounts.json`, which holds no secrets; each account's credentials are in ``AccountCredentials``.
@Observable
final class AccountStore {
	private(set) var accounts: [StreamingAccount] = []
	@ObservationIgnored private var credentials: [StreamingAccount.ID: AccountCredentials] = [:]
	/// Whether changes go to `Accounts.json`, which a store for previews leaves alone
	@ObservationIgnored private let persists: Bool

	private static var listURL: URL {
		AccountStorage.appSupportFolder.appending(path: "Accounts.json", directoryHint: .notDirectory)
	}

	init() {
		persists = true
		if let data = try? Data(contentsOf: Self.listURL) {
			do {
				accounts = try JSONDecoder().decode([StreamingAccount].self, from: data)
			} catch {
				logger.error("Couldn't read the accounts: \(error.localizedDescription, privacy: .public)")
			}
		} else {
			adoptLegacyLogins()
		}
	}

	/// Keeps `accounts` in memory only, for previews: reads and writes no file and adopts no earlier login
	init(inMemory accounts: [StreamingAccount]) {
		persists = false
		self.accounts = accounts
	}
	
	func account(_ id: StreamingAccount.ID) -> StreamingAccount? {
		accounts.first { $0.id == id }
	}

	func credentials(for id: StreamingAccount.ID) -> AccountCredentials {
		if let existing = credentials[id] {
			return existing
		}
		let new = AccountCredentials(accountID: id)
		credentials[id] = new
		return new
	}

	/// The account of `provider` that has `providerUserID`, to notice one that's added again
	func account(provider: StreamingProviderID, providerUserID: String) -> StreamingAccount? {
		accounts.first { $0.provider == provider && $0.providerUserID == providerUserID }
	}

	func add(_ account: StreamingAccount) {
		var account = account
		if account.downloadFolderName == nil, !account.usesLegacyStorage {
			account.downloadFolderName = uniqueDownloadFolderName(for: account)
		}
		accounts.removeAll { $0.id == account.id }
		accounts.append(account)
		save()
	}
	
	/// Like "Alex's Tidal Library", numbered if another account has that name. Folder names on the Mac usually ignore case.
	private func uniqueDownloadFolderName(for account: StreamingAccount) -> String {
		let service = StreamingProviders.provider(for: account.provider)?.descriptor.displayName ?? account.provider.rawValue
		let user = account.displayName
			.replacingOccurrences(of: "/", with: "-")
			.replacingOccurrences(of: ":", with: "-")
			.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
		let base = user.isEmpty || user == service ? "\(service) Library" : "\(user)'s \(service) Library"
		let taken = Set(accounts.filter { $0.id != account.id }.compactMap { $0.downloadFolderName?.lowercased() })
		var name = base
		var number = 2
		while taken.contains(name.lowercased()) {
			name = "\(base) \(number)"
			number += 1
		}
		return name
	}

	func update(_ id: StreamingAccount.ID, _ change: (inout StreamingAccount) -> Void) {
		guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
		var account = accounts[index]
		change(&account)
		guard account != accounts[index] else { return }
		accounts[index] = account
		save()
	}

	/// Forgets the account and deletes its credentials. Its files go with ``AccountStorage/removeAll()`` once its downloads are removed.
	func remove(_ id: StreamingAccount.ID) {
		do {
			try credentials(for: id).removeAll()
		} catch {
			logger.error("Couldn't delete the credentials of an account: \(error.localizedDescription, privacy: .public)")
		}
		credentials[id] = nil
		accounts.removeAll { $0.id == id }
		save()
	}

	private func save() {
		guard persists else { return }
		do {
			try FileManager.default.createDirectory(at: AccountStorage.appSupportFolder, withIntermediateDirectories: true)
			try JSONEncoder().encode(accounts).write(to: Self.listURL, options: .atomic)
		} catch {
			logger.error("Couldn't save the accounts: \(error.localizedDescription, privacy: .public)")
		}
	}

	/// Runs once, when there's no list yet: an earlier version's login becomes the first account, keeping that version's files
	private func adoptLegacyLogins() {
		for provider in StreamingProviders.all {
			let account = StreamingAccount(provider: provider.id, displayName: provider.descriptor.displayName, usesLegacyStorage: true)
			if provider.adoptLegacyLogin(into: credentials(for: account.id)) {
				accounts.append(account)
				logger.info("Copied the login of \(provider.id, privacy: .public) to an account")
				// Only one account can own the old locations
				break
			}
			credentials[account.id] = nil
		}
		save()
	}
}
