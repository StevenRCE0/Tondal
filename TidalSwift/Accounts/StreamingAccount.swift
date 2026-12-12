import Foundation

/// An account of a streaming provider the user added. Each main window shows one account, and an account has at most one main window.
nonisolated struct StreamingAccount: Identifiable, Hashable, Codable, Sendable {
	typealias ID = UUID

	let id: ID
	let provider: StreamingProviderID
	var displayName: String
	/// The provider's own ID of the user, to recognize an account that's added a second time
	var providerUserID: String?
	let addedAt: Date
	/// The account carried over from before there were several keeps the files and settings of that time, see ``AccountStorage``
	let usesLegacyStorage: Bool
	/// The name of the account's default download folder in ~/Music, chosen once when it's added, so that it stays when the display name changes.
	/// Missing for the carried over account and for accounts added before folders had names, see ``AccountStorage/defaultDownloadFolder``.
	var downloadFolderName: String?

	init(id: ID = UUID(), provider: StreamingProviderID, displayName: String, providerUserID: String? = nil, addedAt: Date = .now, usesLegacyStorage: Bool = false, downloadFolderName: String? = nil) {
		self.id = id
		self.provider = provider
		self.displayName = displayName
		self.providerUserID = providerUserID
		self.addedAt = addedAt
		self.usesLegacyStorage = usesLegacyStorage
		self.downloadFolderName = downloadFolderName
	}

	var storage: AccountStorage {
		AccountStorage(accountID: id, isLegacy: usesLegacyStorage, downloadFolderName: downloadFolderName)
	}
}
