import SwiftUI
import TidalSwiftLib

struct RefreshTokenLogin: View {
    let session: Session
    let onSuccess: () -> Void

    @State private var refreshToken = ""
    @State private var clientID = ""
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section("Log in with a Refresh Token") {
                SecureField("Refresh Token", text: $refreshToken)
                TextField("Client ID", text: $clientID)

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }

                Button("Login", action: login)
            }
        }
        .formStyle(.grouped)
    }

    private func login() {
        Task {
            do {
                try await session.login(
                    refreshToken: refreshToken,
                    clientID: clientID
                )
                errorMessage = nil
                onSuccess()
            } catch SessionError.invalidCredentials {
                errorMessage = "Wrong Login Credentials"
            } catch SessionError.network {
                errorMessage =
                    "Couldn't reach Tidal. Check your internet connection."
            } catch {
                errorMessage = "Login failed"
            }
        }
    }
}
