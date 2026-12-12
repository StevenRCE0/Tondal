import AuthenticationServices
import OSLog
import SwiftUI

nonisolated private let logger = Logger(category: "WebAuthLogin")

final class WebAuthLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
	enum Outcome {
		case callback(URL)
		case cancelled
		case failed(any Error)
	}

	private var session: ASWebAuthenticationSession?
	private var sessionID: UUID?
	nonisolated(unsafe) private var anchor: ASPresentationAnchor?

	func start(
		url: URL,
		callback: ASWebAuthenticationSession.Callback = .customScheme("tondal"),
		completion: @escaping @MainActor (Outcome) -> Void = { _ in }
	) {
		cancel()
		let id = UUID()
		let session = ASWebAuthenticationSession(url: url, callback: callback) { @Sendable [weak self] callbackURL, error in
			logger.info("Session finished, callback: \(callbackURL?.scheme ?? "none", privacy: .public), error: \(String(describing: error), privacy: .public)")
			Task { @MainActor in
				guard let self, self.sessionID == id else { return }
				self.session = nil
				self.sessionID = nil
				if let callbackURL {
					completion(.callback(callbackURL))
				} else if let error, (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin {
					completion(.failed(error))
				} else {
					completion(.cancelled)
				}
			}
		}
		anchor = Self.currentWindow()
		session.presentationContextProvider = self
		session.prefersEphemeralWebBrowserSession = false
		self.session = session
		sessionID = id
		if !session.start() {
			self.session = nil
			sessionID = nil
			completion(.failed(ASWebAuthenticationSessionError(.presentationContextInvalid)))
		}
	}

	func cancel() {
		let session = session
		self.session = nil
		sessionID = nil
		session?.cancel()
	}

	nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
		if let anchor {
			return anchor
		}
		if Thread.isMainThread {
			return MainActor.assumeIsolated { ASPresentationAnchor() }
		}
		return DispatchQueue.main.sync { ASPresentationAnchor() }
	}

	private static func currentWindow() -> ASPresentationAnchor {
		#if canImport(AppKit)
		NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? ASPresentationAnchor()
		#else
		UIApplication.shared.connectedScenes
			.compactMap { $0 as? UIWindowScene }
			.flatMap(\.windows)
			.first(where: \.isKeyWindow) ?? ASPresentationAnchor()
		#endif
	}
}
