import SwiftUI

struct AddAccountView: View {
    @Environment(TidalSwiftAppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow

    @State private var path = NavigationPath()
    @State private var pending: PendingAccount?
    @State private var message: String?

    var body: some View {
        NavigationStack(path: $path) {
            providerList
                .navigationDestination(for: StreamingProviderID.self) { providerID in
                    loginPage(for: providerID)
                }
        }
        .onChange(of: path.count) { _, count in
            if count == 0 {
                discardPending()
            }
        }
        .onDisappear(perform: discardPending)
    }

    private var providerList: some View {
        Form {
            Section {
                ForEach(StreamingProviders.all, id: \.id) { provider in
                    NavigationLink(value: provider.id) {
                        HStack {
                            Label(
                                provider.descriptor.displayName,
                                systemImage: provider.descriptor.iconSystemName
                            )
                            if provider.descriptor.isExperimental {
                                Spacer()
                                Text("Experimental")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } footer: {
                if let message {
                    Text(message)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .settingsDetailToolbar(title: "Add Account")
    }

    private func loginPage(for providerID: StreamingProviderID) -> some View {
        ScrollView {
            if let pending, pending.provider == providerID {
                StreamingLoginViews.view(for: pending.service, onSuccess: finish)
                    .padding(Sheet.sectionSpacing)
            } else {
                ProgressView()
                    .padding(Sheet.sectionSpacing)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .settingsDetailToolbar(
            title: StreamingProviders.provider(for: providerID)?
                .descriptor.displayName ?? providerID.rawValue,
            onBack: { path = NavigationPath() }
        )
        .onAppear {
            startPending(for: providerID)
        }
    }

    private func startPending(for providerID: StreamingProviderID) {
        guard pending?.provider != providerID,
              let provider = StreamingProviders.provider(for: providerID) else {
            return
        }
        discardPending()
        message = nil
        let id = StreamingAccount.ID()
        let credentials = AccountCredentials(accountID: id)
        pending = PendingAccount(
            id: id,
            provider: provider.id,
            credentials: credentials,
            service: provider.makeService(credentials: credentials)
        )
    }

    private func discardPending() {
        guard let pending else { return }
        self.pending = nil
        guard !pending.isAdded else { return }
        try? pending.credentials.removeAll()
        Task {
            await pending.service.logout()
        }
    }

    private func finish() {
        guard let pending else { return }
        pending.service.persistSession()
        Task {
            let info = try? await pending.service.account()
            if let info,
                let existing = appModel.accounts.account(
                    provider: pending.provider,
                    providerUserID: info.id
                )
            {
                path = NavigationPath()
                discardPending()
                message = "\(existing.displayName) is already added."
                appModel.accountsSelection = .account(existing.id)
                return
            }
            let account = StreamingAccount(
                id: pending.id,
                provider: pending.provider,
                displayName: info?.displayName
                    ?? pending.service.descriptor.displayName,
                providerUserID: info?.id
            )
            pending.isAdded = true
            self.pending = nil
            path = NavigationPath()
            appModel.addAccount(account)
            appModel.showWindow(for: account.id, using: openWindow)
        }
    }
}

private final class PendingAccount {
    let id: StreamingAccount.ID
    let provider: StreamingProviderID
    let credentials: AccountCredentials
    let service: any StreamingService
    var isAdded = false

    init(
        id: StreamingAccount.ID,
        provider: StreamingProviderID,
        credentials: AccountCredentials,
        service: any StreamingService
    ) {
        self.id = id
        self.provider = provider
        self.credentials = credentials
        self.service = service
    }
}

#Preview {
    let appModel = TidalSwiftAppModel(accounts: AccountStore(inMemory: []))
    AddAccountView()
        .environment(appModel)
        .environment(appModel.accounts)
        .frame(width: 600, height: 520)
}
