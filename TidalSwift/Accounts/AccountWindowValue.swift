import Foundation

/// What a main window shows. Each account has at most one window, whose ID is the account's, so opening it again brings it forward.
nonisolated struct AccountWindowValue: Codable, Hashable, Sendable {
	let accountID: StreamingAccount.ID
	let windowID: UUID

	init(accountID: StreamingAccount.ID) {
		self.accountID = accountID
		windowID = accountID
	}

	/// The account's one window, for a value restored from when an account could have several
	var canonical: AccountWindowValue {
		AccountWindowValue(accountID: accountID)
	}

	private enum CodingKeys: String, CodingKey {
		case accountID
		case windowID
	}

	/// Windows restored from before accounts had several hold only the account's ID, which then names the window too
	init(from decoder: any Decoder) throws {
		if let container = try? decoder.container(keyedBy: CodingKeys.self),
		   let accountID = try? container.decode(StreamingAccount.ID.self, forKey: .accountID) {
			self.accountID = accountID
			windowID = try container.decode(UUID.self, forKey: .windowID)
		} else {
			let accountID = try decoder.singleValueContainer().decode(StreamingAccount.ID.self)
			self.accountID = accountID
			windowID = accountID
		}
	}
}
