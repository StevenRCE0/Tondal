import Foundation
import Security

/// The secrets of one account, kept in a single generic password item of the login keychain.
///
/// The item holds named values only the provider reads, e.g. Tidal's two logins. The app never stores credentials anywhere else.
/// It doesn't use the data protection keychain, as that needs a provisioning profile.
final class AccountCredentials {
	static let keychainService = (Bundle.main.bundleIdentifier ?? "org.rcex.TidalSwift") + ".accounts"

	let accountID: StreamingAccount.ID
	/// What the item holds, read once
	private var values: [String: Data]?

	init(accountID: StreamingAccount.ID) {
		self.accountID = accountID
	}

	func value(for name: String) throws -> Data? {
		try loadedValues()[name]
	}

	func setValue(_ data: Data?, for name: String) throws {
		var updated = try loadedValues()
		guard updated[name] != data else { return }
		updated[name] = data
		try write(updated)
	}

	func removeAll() throws {
		let status = SecItemDelete(baseQuery as CFDictionary)
		guard status == errSecSuccess || status == errSecItemNotFound else {
			throw KeychainError(status: status)
		}
		values = [:]
	}

	private var baseQuery: [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: Self.keychainService,
			kSecAttrAccount as String: accountID.uuidString,
		]
	}

	private func loadedValues() throws -> [String: Data] {
		if let values {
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
		values = loaded
		return loaded
	}

	private func write(_ newValues: [String: Data]) throws {
		if newValues.isEmpty {
			try removeAll()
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
		values = newValues
	}
}

nonisolated struct KeychainError: LocalizedError {
	let status: OSStatus

	var errorDescription: String? {
		SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
	}
}
