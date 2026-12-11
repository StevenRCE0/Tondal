//
//  RefreshTokenLogin.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct RefreshTokenLogin: View {
	let session: Session
	let onSuccess: () -> Void
	
	@State private var refreshToken = ""
	@State private var clientID = ""
	@State private var errorMessage: String?
	
	var body: some View {
		VStack {
			SecureField("Refresh Token", text: $refreshToken)
			
			TextField("Client ID", text: $clientID)
			
			if let errorMessage {
				Text(errorMessage)
					.foregroundStyle(.red)
			}
			
			Button("Login", action: login)
		}
		.padding()
	}
	
	private func login() {
		Task {
			do {
				try await session.login(refreshToken: refreshToken, clientID: clientID)
				errorMessage = nil
				onSuccess()
			} catch SessionError.invalidCredentials {
				errorMessage = "Wrong Login Credentials"
			} catch SessionError.network {
				errorMessage = "Couldn't reach Tidal. Check your internet connection."
			} catch {
				errorMessage = "Login failed"
			}
		}
	}
}
