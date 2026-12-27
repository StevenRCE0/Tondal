import Foundation
import TidalSwiftLib

extension TidalStreamingService {
	var isLoggedIn: Bool {
		!loginKinds.isEmpty
	}
	
	func restoreSession() async -> Bool {
		let isRestored = await session.loadSession()
		if isRestored {
			await updateLogins()
		}
		return isRestored
	}
	
	/// The session stores every change by itself. This tries again what the Keychain refused.
	func persistSession() {
		Task {
			await session.saveConfig()
		}
	}
	
	func refreshCredentialsIfNeeded() async throws {
		do {
			try await session.refreshAccessTokenIfNeeded()
		} catch let error as SessionError {
			throw StreamingServiceError(error)
		}
	}
	
	func logout() async {
		pendingWebLogin = nil
		loginKinds = []
		await session.logout()
	}
	
	func account() async throws -> MediaAccount {
		let userId = try await session.userId.orThrow(.notLoggedIn)
		async let subscription = session.subscriptionInfo()
		let user = try await session.user(userId: userId).orThrow()
		return await user.media(subscription: subscription)
	}
	
	func startDeviceLogin() -> AsyncStream<DeviceLoginState> {
		let states = session.startAuthorization()
		return AsyncStream { continuation in
			let task = Task {
				for await state in states {
					continuation.yield(DeviceLoginState(state))
				}
				continuation.finish()
			}
			continuation.onTermination = { _ in
				task.cancel()
			}
		}
	}
	
	func startWebLogin() throws -> WebLoginRequest {
		let authorization = session.startPKCEAuthorization()
		pendingWebLogin = authorization
		return WebLoginRequest(loginURL: authorization.loginUrl, redirectURL: PKCEAuthorization.redirectUrl)
	}
	
	func finishWebLogin(_ request: WebLoginRequest, callbackURL: URL) async throws {
		guard let authorization = pendingWebLogin, authorization.loginUrl == request.loginURL else {
			throw StreamingServiceError.requestFailed
		}
		do {
			try await session.finishPKCEAuthorization(authorization, redirectUrl: callbackURL)
			pendingWebLogin = nil
			await updateLogins()
		} catch let error as SessionError {
			throw StreamingServiceError(error)
		}
	}
}

extension DeviceLoginState {
	init(_ state: Session.AuthorizationState) {
		switch state {
		case .waiting:
			self = .waiting
		case let .pending(loginUrl, expiration):
			self = .pending(loginURL: loginUrl, expiration: expiration)
		case .success:
			self = .success
		case let .failure(error):
			self = .failure((error as? SessionError).map(StreamingServiceError.init) ?? error)
		}
	}
}

extension StreamingServiceError {
	init(_ error: SessionError) {
		switch error {
		case .notLoggedIn:
			self = .notLoggedIn
		case let .invalidCredentials(description):
			self = .invalidCredentials(description: description)
		case let .network(underlying):
			self = .network(underlying: underlying)
		case .unexpectedResponse, .differentAccount:
			self = .requestFailed
		}
	}
}
