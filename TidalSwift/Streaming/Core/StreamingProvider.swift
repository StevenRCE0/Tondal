import Foundation

/// Makes the services for one provider's accounts. Register a provider in ``StreamingProviders/all``.
protocol StreamingProvider {
	var descriptor: StreamingProviderDescriptor { get }
	/// A service for one account, which keeps its credentials in `credentials` and nowhere else
	func makeService(credentials: AccountCredentials) -> any StreamingService
	/// Copies a login an earlier version of the app stored on its own into `credentials`. Returns whether there was one.
	/// The original stays, so that version still finds it, until ``removeLegacyLogin()``.
	func adoptLegacyLogin(into credentials: AccountCredentials) -> Bool
	/// Deletes what ``adoptLegacyLogin(into:)`` copied from, as the account that came from it is removed
	func removeLegacyLogin()
}

extension StreamingProvider {
	var id: StreamingProviderID {
		descriptor.id
	}
	
	func adoptLegacyLogin(into credentials: AccountCredentials) -> Bool {
		false
	}
	
	func removeLegacyLogin() {}
}
