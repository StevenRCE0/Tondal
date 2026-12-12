import Foundation
@preconcurrency import NeteaseCloudMusicAPI
import OSLog

private let logger = Logger(category: "NeteaseStreamingService")

extension NeteaseStreamingService {
	/// The cookie that carries the login
	private static let loginCookie = "MUSIC_U"
	/// How often ``refreshCredentialsIfNeeded()`` renews the login
	private static let refreshInterval: TimeInterval = 12 * 60 * 60
	/// How long a QR code is shown before a fresh one replaces it. NetEase also expires codes on its own.
	private static let qrCodeLifetime: TimeInterval = 5 * 60
	private static let pollInterval: Duration = .seconds(2)

	var isLoggedIn: Bool {
		client.currentCookies[Self.loginCookie] != nil
	}

	func restoreSession() -> Bool {
		do {
			guard let data = try credentials.value(for: CredentialName.cookies) else {
				return false
			}
			let cookies = try JSONDecoder().decode([String: String].self, from: data)
			resetClient()
			client.setCookie(cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
			userID = try credentials.value(for: CredentialName.userID).flatMap { Int(String(decoding: $0, as: UTF8.self)) }
		} catch {
			logger.error("Couldn't read the NetEase login: \(error.localizedDescription, privacy: .public)")
		}
		return isLoggedIn
	}

	func persistSession() {
		guard isLoggedIn else { return }
		do {
			try credentials.setValue(JSONEncoder().encode(client.currentCookies), for: CredentialName.cookies)
			try credentials.setValue(userID.map { Data(String($0).utf8) }, for: CredentialName.userID)
		} catch {
			logger.error("Couldn't save the NetEase login: \(error.localizedDescription, privacy: .public)")
		}
	}

	func refreshCredentialsIfNeeded() async throws {
		guard isLoggedIn else {
			throw StreamingServiceError.notLoggedIn
		}
		if let lastCredentialRefresh, Date.now.timeIntervalSince(lastCredentialRefresh) < Self.refreshInterval {
			return
		}
		do {
			try await call { try await client.loginRefresh() }
		} catch StreamingServiceError.notLoggedIn {
			throw StreamingServiceError.invalidCredentials(description: "NetEase ended the login. Please log in again.")
		}
		lastCredentialRefresh = .now
	}

	func logout() {
		let client = client
		if client.currentCookies[Self.loginCookie] != nil {
			Task {
				_ = try? await client.logout()
			}
		}
		resetClient()
		do {
			try credentials.setValue(nil, for: CredentialName.cookies)
			try credentials.setValue(nil, for: CredentialName.userID)
		} catch {
			logger.error("Couldn't delete the NetEase login: \(error.localizedDescription, privacy: .public)")
		}
	}

	func account() async throws -> MediaAccount {
		guard isLoggedIn else {
			throw StreamingServiceError.notLoggedIn
		}
		let answer = try await call(NeteaseAccountAnswer.self) { try await client.userAccount() }
		guard let account = answer.media, let profile = answer.profile else {
			throw StreamingServiceError.notLoggedIn
		}
		userID = profile.userId
		return account
	}

	/// The QR code login: NetEase's phone app scans `loginURL` and asks the user to confirm.
	/// A code that expires is replaced by a new one, which comes as another `.pending`.
	func startDeviceLogin() -> AsyncStream<DeviceLoginState> {
		AsyncStream { continuation in
			let task = Task {
				do {
					try await runQRCodeLogin { continuation.yield($0) }
					continuation.yield(.success)
				} catch is CancellationError {
				} catch {
					continuation.yield(.failure(Self.streamingError(error)))
				}
				continuation.finish()
			}
			continuation.onTermination = { _ in
				task.cancel()
			}
		}
	}

	private func runQRCodeLogin(report: (DeviceLoginState) -> Void) async throws {
		report(.waiting)
		while true {
			let key = try await call { try await client.loginQrKey() }["unikey"] as? String
			guard let key, let loginURL = URL(string: "https://music.163.com/login?codekey=\(key)") else {
				throw StreamingServiceError.requestFailed
			}
			let expiration = Date.now.addingTimeInterval(Self.qrCodeLifetime)
			report(.pending(loginURL: loginURL, expiration: expiration))
			var isScanned = false
			polling: while Date.now < expiration {
				try await Task.sleep(for: Self.pollInterval)
				let body: [String: Any]
				do {
					body = try await client.loginQrCheck(key: key).body
				} catch {
					throw Self.streamingError(error)
				}
				switch body["code"] as? Int {
				case 801:
					break
				case 802:
					if !isScanned {
						isScanned = true
						report(.scanned)
					}
				case 803:
					if !isLoggedIn, let cookie = body["cookie"] as? String {
						adoptLoginCookies(cookie)
					}
					guard isLoggedIn else {
						throw StreamingServiceError.invalidCredentials(description: "NetEase didn't hand over the login. Try again.")
					}
					_ = try await account()
					persistSession()
					return
				case 800:
					break polling
				default:
					throw StreamingServiceError.requestFailed
				}
			}
		}
	}

	/// The answer to a confirmed QR code repeats its Set-Cookie headers as one string, attributes and all
	private func adoptLoginCookies(_ cookie: String) {
		let attributes: Set<String> = ["max-age", "expires", "path", "domain", "secure", "httponly", "samesite"]
		let pairs = cookie
			.split(separator: ";")
			.compactMap { part -> String? in
				let pair = part.trimmingCharacters(in: .whitespaces)
				guard let name = pair.split(separator: "=", maxSplits: 1).first,
					  !attributes.contains(name.lowercased()),
					  pair.contains("=") else {
					return nil
				}
				return pair
			}
		client.setCookie(pairs.joined(separator: "; "))
	}
}
