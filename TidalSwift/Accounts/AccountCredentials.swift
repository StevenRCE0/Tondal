import Foundation
import Security
import Synchronization

/// The secrets of one account, kept in a single generic password item of the login keychain.
///
/// The item holds named values only the provider reads, e.g. Tidal's two logins. The app never stores credentials anywhere else.
/// It doesn't use the data protection keychain, as that needs a provisioning profile.
/// Usable from any actor: TidalSwiftLib's session reads and writes its logins on its own.
nonisolated final class AccountCredentials: Sendable {
	static let keychainService = (Bundle.main.bundleIdentifier ?? "org.rcex.TidalSwift") + ".accounts"

	private struct Contents {
		/// What the item holds, read once
		var values: [String: Data]?
		var isRemoved = false
	}

	let accountID: StreamingAccount.ID
	private let contents = Mutex(Contents())

	init(accountID: StreamingAccount.ID) {
		self.accountID = accountID
	}

	func value(for name: String) throws -> Data? {
		try contents.withLock { contents in
			try loadedValues(&contents)[name]
		}
	}

	/// Does nothing once the account's credentials were removed, so a token refresh that ends late can't bring them back
	func setValue(_ data: Data?, for name: String) throws {
		try contents.withLock { contents in
			guard !contents.isRemoved else { return }
			var updated = try loadedValues(&contents)
			guard updated[name] != data else { return }
			updated[name] = data
			try write(updated)
			contents.values = updated
		}
	}

	/// Deletes the credentials for good, as their account is removed
	func removeAll() throws {
		try contents.withLock { contents in
			contents.isRemoved = true
			contents.values = [:]
			try deleteItem()
		}
	}

	private var baseQuery: [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: Self.keychainService,
			kSecAttrAccount as String: accountID.uuidString,
		]
	}

	private func loadedValues(_ contents: inout Contents) throws -> [String: Data] {
		if let values = contents.values {
			return values
		}
		var query = baseQuery
		query[kSecReturnData as String] = true
		query[kSecMatchLimit as String] = kSecMatchLimitOne
		var result: CFTypeRef?
		let status = SecItemCopyMatching(query as CFDictionary, &result)
		let loaded: [String: Data]
		switch status {
		case errSecSuccess:
			loaded = try (result as? Data).map { try JSONDecoder().decode([String: Data].self, from: $0) } ?? [:]
		case errSecItemNotFound:
			loaded = [:]
		default:
			throw KeychainError(status: status)
		}
		contents.values = loaded
		return loaded
	}

	private func deleteItem() throws {
		let status = SecItemDelete(baseQuery as CFDictionary)
		guard status == errSecSuccess || status == errSecItemNotFound else {
			throw KeychainError(status: status)
		}
	}

	private func write(_ newValues: [String: Data]) throws {
		guard !newValues.isEmpty else {
			try deleteItem()
			return
		}
		let data = try JSONEncoder().encode(newValues)
		let status = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
		if status == errSecItemNotFound {
			var item = baseQuery
			item[kSecValueData as String] = data
			item[kSecAttrLabel as String] = "Tondal Account"
			let addStatus = SecItemAdd(item as CFDictionary, nil)
			guard addStatus == errSecSuccess else {
				throw KeychainError(status: addStatus)
			}
		} else if status != errSecSuccess {
			throw KeychainError(status: status)
		}
	}
}

nonisolated struct KeychainError: LocalizedError {
	let status: OSStatus

	var errorDescription: String? {
		SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
	}
}
