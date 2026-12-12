import AuthenticationServices
import SwiftUI
import TidalSwiftLib

struct TidalLoginCard: View {
    let kind: LoginKind
    let session: Session
    var isAdding = false
    let onSuccess: () -> Void

    @Environment(\.openURL) private var openURL

    @State private var webAuthLogin = WebAuthLogin()
    @State private var deviceTask: Task<Void, Never>?
    @State private var isWaiting = false
    @State private var isFinishing = false
    @State private var manualAuthorization: PKCEAuthorization?
    @State private var pastedURL = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Sheet.itemSpacing) {
            TidalLoginKindDescription(kind: kind, isAdding: isAdding)
            Spacer(minLength: 0)

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if manualAuthorization != nil {
                HStack {
                    TextField(
                        "Paste the Final URL",
                        text: $pastedURL
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                    .onSubmit(finishManually)
                    Button("Continue", action: finishManually)
                        .disabled(pastedURL.isEmpty || isFinishing)
                }
            } else {
                Button(action: logIn) {
                    if isWaiting || isFinishing {
                        HStack(spacing: Inline.spacing) {
                            ProgressView()
                                .controlSize(.small)
                            Text(
                                isFinishing
                                    ? "Completing login…"
                                    : "Waiting for the login…"
                            )
                        }
                        .frame(maxWidth: 240)
                    } else {
                        Text("Log In")
                            .frame(maxWidth: 240)
                    }
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.borderedProminent)
                .disabled(isWaiting || isFinishing)
            }

            Group {
                if isWaiting || manualAuthorization != nil {
                    Button("Cancel", action: cancel)
                } else {
                    Button("Sign In Manually", action: signInManually)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .disabled(isFinishing)
        }
        .padding()
        .frame(
            maxWidth: 360,
            maxHeight: .infinity,
            alignment: .topLeading
        )
        .background(
            RoundedRectangle(cornerRadius: Sheet.cornerRadius).strokeBorder(
                .separator
            )
        )
        .onDisappear(perform: cancel)
    }

    private func logIn() {
        switch kind {
        case .device:
            startDeviceLogin { loginUrl in
                webAuthLogin.start(url: loginUrl) { outcome in
                    switch outcome {
                    case .callback:
                        break
                    case .cancelled:
                        cancel()
                    case .failed(let error):
                        cancel()
                        errorMessage = error.localizedDescription
                    }
                }
            }
        case .pkce:
            cancel()
            manualAuthorization = nil
            errorMessage = nil
            let authorization = session.startPKCEAuthorization(
                redirectUrl: PKCEAuthorization.appRedirectUrl
            )
            isWaiting = true
            webAuthLogin.start(
                url: authorization.loginUrl,
                callback: .customScheme(
                    PKCEAuthorization.appRedirectUrl.scheme ?? "tidal"
                )
            ) { outcome in
                isWaiting = false
                switch outcome {
                case .callback(let url) where authorization.isCallback(url):
                    complete(authorization, redirectUrl: url)
                case .callback:
                    errorMessage =
                        "Tidal didn't hand back the login. Try again."
                case .cancelled:
                    break
                case .failed(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func signInManually() {
        switch kind {
        case .device:
            manualAuthorization = nil
            startDeviceLogin { loginUrl in
                openURL(loginUrl)
            }
        case .pkce:
            cancel()
            errorMessage = nil
            pastedURL = ""
            let authorization = session.startPKCEAuthorization()
            manualAuthorization = authorization
            openURL(authorization.loginUrl)
        }
    }

    private func startDeviceLogin(open: @escaping (URL) -> Void) {
        cancel()
        errorMessage = nil
        isWaiting = true
        deviceTask = Task {
            var didOpen = false
            for await state in session.startAuthorization() {
                switch state {
                case .waiting:
                    break
                case .pending(let loginUrl, _):
                    if !didOpen {
                        didOpen = true
                        open(loginUrl)
                    }
                case .success:
                    webAuthLogin.cancel()
                    isWaiting = false
                    onSuccess()
                case .failure(let error):
                    webAuthLogin.cancel()
                    isWaiting = false
                    errorMessage = loginMessage(for: error)
                }
            }
        }
    }

    private func finishManually() {
        guard let authorization = manualAuthorization else { return }
        guard
            let url = URL(
                string: pastedURL.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            ),
            authorization.isCallback(url)
        else {
            errorMessage = "That's not the address of the page Tidal ends on."
            return
        }
        complete(authorization, redirectUrl: url)
    }

    private func complete(_ authorization: PKCEAuthorization, redirectUrl: URL)
    {
        isFinishing = true
        errorMessage = nil
        Task {
            defer { isFinishing = false }
            do {
                try await session.finishPKCEAuthorization(
                    authorization,
                    redirectUrl: redirectUrl
                )
                manualAuthorization = nil
                onSuccess()
            } catch SessionError.invalidCredentials(let description) {
                errorMessage =
                    description ?? "Tidal rejected the login. Try again."
            } catch {
                errorMessage = loginMessage(for: error)
            }
        }
    }

    private func cancel() {
        deviceTask?.cancel()
        deviceTask = nil
        manualAuthorization = nil
        webAuthLogin.cancel()
        isWaiting = false
    }
}
