import SwiftUI
import TidalSwiftLib

struct TidalAccountSections: View {
    let model: TidalAccountModel

    @State private var loggingIn: LoginKind?
    @State private var refreshMessage: String?

    var body: some View {
        TidalAccountSectionsContent(
            info: model.info,
            loginKinds: model.loginInfo.loginKinds,
            message: refreshMessage,
            onLogIn: { loggingIn = $0 },
            onRefresh: refresh
        )
        .onChange(of: model.loginInfo.addingKind, initial: true) { _, kind in
            guard let kind else { return }
            model.loginInfo.addingKind = nil
            loggingIn = kind
        }
        .sheet(item: $loggingIn) { kind in
            TidalLoginSheet(model: model, kind: kind)
        }
    }

    private func refresh(_ kind: LoginKind) {
        refreshMessage = nil
        Task {
            do {
                try await model.refreshLogin(kind)
                refreshMessage = "Refreshed the \(kind.name) login."
            } catch {
                refreshMessage = loginMessage(for: error)
            }
        }
    }
}

struct TidalAccountSectionsContent: View {
    let info: MediaAccount?
    let loginKinds: Set<LoginKind>
    var message: String?
    var onLogIn: (LoginKind) -> Void = { _ in }
    var onRefresh: (LoginKind) -> Void = { _ in }

    var body: some View {
        Section("Information") {
            if let info {
                LabeledContent("Email", value: info.email ?? "–")
                LabeledContent("Country", value: info.countryCode ?? "–")
                LabeledContent("Plan", value: info.subscription ?? "–")
                LabeledContent(
                    "Best Quality",
                    value: info.bestQuality?.name ?? "–"
                )
            } else if loginKinds.isEmpty {
                Text("Not logged in. Log in again under Logins.")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }

        Section {
            ForEach(LoginKind.allCases, id: \.self) { kind in
                LabeledContent(kind.name) {
                    if loginKinds.contains(kind) {
                        HStack(spacing: ListRow.spacing) {
                            Label(
                                "Logged In",
                                systemImage: "checkmark.circle.fill"
                            )
                            .foregroundStyle(.secondary)
                            Menu {
                                Button("Refresh") {
                                    onRefresh(kind)
                                }
                                Button("Log In Again…") {
                                    onLogIn(kind)
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .tint(.secondary)
                            .fixedSize()
                            .help("More")
                            .accessibilityLabel("More for \(kind.name)")
                        }
                    } else {
                        Button(loginKinds.isEmpty ? "Log In…" : "Add Login…") {
                            onLogIn(kind)
                        }
                    }
                }
            }
        } header: {
            Text("Logins")
        } footer: {
            VStack(alignment: .leading, spacing: Metadata.lineSpacing) {
                if let message {
                    Text(message)
                }
                Text("With both logins, Tondal plays Hi-Res and Dolby Atmos.")
            }
        }
    }
}

private struct TidalLoginSheet: View {
    let model: TidalAccountModel
    let kind: LoginKind

    @Environment(\.dismiss) private var dismiss

    private var isLoggingInAgain: Bool {
        model.loginInfo.loginKinds.contains(kind)
    }

    private var isAdding: Bool {
        !isLoggingInAgain && !model.loginInfo.loginKinds.isEmpty
    }

    private var title: String {
        if isLoggingInAgain {
            "Log In Again with \(kind.name)"
        } else if isAdding {
            "Add \(kind.name) Login"
        } else {
            "Log In with \(kind.name)"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Sheet.contentSpacing) {
                Text(title)
                    .font(.title2)
                TidalLoginCard(
                    kind: kind,
                    session: model.session,
                    isAdding: isAdding,
                    onSuccess: finish
                )
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 440, idealWidth: 480, minHeight: 360)
        #endif
    }

    private func finish() {
        model.finishLogin()
        dismiss()
    }
}

extension AudioQualityTier {
    fileprivate var name: String {
        switch self {
        case .lossyLow: "Low (96 kbps)"
        case .lossyHigh: "Low (320 kbps)"
        case .lossless: "High (Lossless)"
        case .hiResLossless: "Max (Hi-Res Lossless)"
        }
    }
}

extension LoginKind: @retroactive Identifiable {
    public var id: Self {
        self
    }
}

#Preview {
    Form {
        TidalAccountSectionsContent(
            info: MediaAccount(
                id: "123456",
                displayName: "Alex Morgan",
                email: "alex@example.com",
                countryCode: "DE",
                subscription: "HiFi Plus",
                bestQuality: .hiResLossless
            ),
            loginKinds: [.device]
        )
    }
    .formStyle(.grouped)
    .frame(width: 560, height: 420)
}
