import Foundation

nonisolated enum DeviceLoginState: Sendable {
	case waiting
	/// Show `loginURL` to the user, who approves the login there before `expiration`. A QR code login shows it as a QR code.
	case pending(loginURL: URL, expiration: Date)
	/// The user scanned the QR code and still has to confirm the login on the phone
	case scanned
	case success
	case failure(any Error)
}

/// A started browser login. Open `loginURL`, then hand the URL the browser is redirected to to ``StreamingAuthentication/finishWebLogin(_:callbackURL:)``.
nonisolated struct WebLoginRequest: Hashable, Sendable {
	let loginURL: URL
	let redirectURL: URL
	
	func isCallback(_ url: URL) -> Bool {
		url.absoluteString.hasPrefix(redirectURL.absoluteString)
	}
}

/// Logging in and out, and keeping the credentials. Services store credentials themselves, preferably in the keychain.
protocol StreamingAuthentication: AnyObject {
	var isLoggedIn: Bool { get }
	/// Loads stored credentials. Returns whether there were any.
	func restoreSession() async -> Bool
	/// Writes changed credentials, e.g. after a token refresh. Called regularly and when the app quits.
	func persistSession()
	func refreshCredentialsIfNeeded() async throws
	/// Removes all stored credentials
	func logout() async
	func account() async throws -> MediaAccount
	
	/// Runs the device code or QR code flow, see ``StreamingLoginMethod``. Cancelling the consumer of the stream stops the polling.
	func startDeviceLogin() -> AsyncStream<DeviceLoginState>
	func startWebLogin() throws -> WebLoginRequest
	func finishWebLogin(_ request: WebLoginRequest, callbackURL: URL) async throws
}

extension StreamingAuthentication {
	func startDeviceLogin() -> AsyncStream<DeviceLoginState> {
		AsyncStream { continuation in
			continuation.yield(.failure(StreamingServiceError.loginMethodUnavailable(.deviceCode)))
			continuation.finish()
		}
	}
	
	func startWebLogin() throws -> WebLoginRequest {
		throw StreamingServiceError.loginMethodUnavailable(.webRedirect)
	}
	
	func finishWebLogin(_ request: WebLoginRequest, callbackURL: URL) async throws {
		throw StreamingServiceError.loginMethodUnavailable(.webRedirect)
	}
}
