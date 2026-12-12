import Foundation
import OSLog
import TidalSwiftLib

private let logger = Logger(category: "TidalProvider")

struct TidalProvider: StreamingProvider {
	var descriptor: StreamingProviderDescriptor {
		TidalStreamingService.descriptor
	}
	
	func makeService(credentials: AccountCredentials) -> any StreamingService {
		TidalStreamingService(session: Session(config: nil, credentialStore: TidalCredentialStore(account: credentials)))
	}
	
	/// Versions before accounts kept the login in two Keychain items under the bundle identifier, which TidalSwiftLib wrote itself
	private var legacyStore: KeychainCredentialStore {
		KeychainCredentialStore(service: Bundle.main.bundleIdentifier ?? "org.rcex.TidalSwift")
	}
	
	func adoptLegacyLogin(into credentials: AccountCredentials) -> Bool {
		let legacyStore = legacyStore
		let legacy = Session(config: nil, credentialStore: legacyStore)
		// Loading also moves what even older versions kept in UserDefaults into the Keychain items
		guard !legacy.loginKinds.isEmpty, legacy.loadSession() else { return false }
		do {
			for slot in CredentialSlot.allCases {
				try credentials.setValue(legacyStore.credentials(for: slot), for: slot.rawValue)
			}
		} catch {
			logger.error("Couldn't copy the login to the account: \(error.localizedDescription, privacy: .public)")
			return false
		}
		return true
	}
	
	func removeLegacyLogin() {
		Session(config: nil, credentialStore: legacyStore).deletePersistentInformation()
	}
}

/// Keeps a session's logins in its account's Keychain item, one value per slot
struct TidalCredentialStore: CredentialStore {
	let account: AccountCredentials
	
	func credentials(for slot: CredentialSlot) throws -> Data? {
		try account.value(for: slot.rawValue)
	}
	
	func saveCredentials(_ data: Data, for slot: CredentialSlot) throws {
		try account.setValue(data, for: slot.rawValue)
	}
	
	func deleteCredentials(for slot: CredentialSlot) throws {
		try account.setValue(nil, for: slot.rawValue)
	}
}
