//
//  PKCELogin.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct PKCELogin: View {
	let session: Session
	let onSuccess: () -> Void
	
	@Environment(\.openURL) private var openURL
	
	@State private var authorization: PKCEAuthorization?
	@State private var redirectUrl = ""
	@State private var errorMessage: String?
	@State private var isFinishing = false
	@State private var showsManualFallback = false
	
	var body: some View {
		VStack(spacing: Sheet.contentSpacing) {
			if let authorization {
				LoginWebContainer(
					url: authorization.loginUrl,
					shouldInterceptRedirect: { PKCEAuthorization.isRedirect($0) },
					onRedirect: handleRedirect,
					isFinishing: isFinishing
				)
			} else {
				ProgressView("Starting login…")
					.frame(maxWidth: .infinity, minHeight: 420)
			}
			
			if let errorMessage {
				Text(errorMessage)
					.foregroundStyle(.red)
					.font(.callout)
			}
			
			HStack {
				Button("Reload", action: start)
				
				if let authorization {
					Button("Open in Browser") {
						openURL(authorization.loginUrl)
					}
				}
				
				Spacer()
				
				Button(showsManualFallback ? "Hide Manual Paste" : "Paste URL Manually") {
					showsManualFallback.toggle()
				}
				.buttonStyle(.plain)
				.foregroundStyle(.secondary)
			}
			.font(.callout)
			
			if showsManualFallback {
				HStack {
					TextField("Address of the Error Page", text: $redirectUrl)
						.disabled(authorization == nil)
					Button("Login", action: finishManually)
						.disabled(authorization == nil || redirectUrl.isEmpty || isFinishing)
				}
			}
		}
		.onAppear {
			if authorization == nil {
				start()
			}
		}
	}
	
	private func start() {
		authorization = session.startPKCEAuthorization()
		errorMessage = nil
		redirectUrl = ""
	}
	
	private func handleRedirect(_ url: URL) {
		guard let authorization, !isFinishing else { return }
		complete(authorization, redirectUrl: url)
	}
	
	private func finishManually() {
		guard let authorization else { return }
		guard let url = URL(string: redirectUrl.trimmingCharacters(in: .whitespacesAndNewlines)),
			  PKCEAuthorization.isRedirect(url)
		else {
			errorMessage = "That's not the address of the error page"
			return
		}
		complete(authorization, redirectUrl: url)
	}
	
	private func complete(_ authorization: PKCEAuthorization, redirectUrl: URL) {
		isFinishing = true
		Task {
			defer { isFinishing = false }
			do {
				try await session.finishPKCEAuthorization(authorization, redirectUrl: redirectUrl)
				errorMessage = nil
				onSuccess()
			} catch SessionError.invalidCredentials(let description) {
				errorMessage = description ?? "Tidal rejected the login. Reload and try again."
			} catch {
				errorMessage = loginMessage(for: error)
			}
		}
	}
}
