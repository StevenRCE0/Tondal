import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

    @Environment(TidalSwiftAppModel.self) private var appModel
    @Environment(AccountStore.self) private var accounts

    @State private var sidebarIconCenterX: CGFloat?

    var body: some View {
        Group {
            switch appModel.settingsSelection ?? .accounts {
            case .accounts:
                NavigationSplitView(columnVisibility: .constant(.all)) {
                    sidebar
                } content: {
                    AccountsContentColumn()
                        .navigationSplitViewColumnWidth(240)
                        .toolbar {
                            ToolbarItem(placement: .primaryAction) {
                                Button("Add Account", systemImage: "plus") {
                                    appModel.accountsSelection = .add
                                }
                            }
                        }
                } detail: {
                    accountDetail
                        .frame(minWidth: 380)
                }
            case .sonos:
                NavigationSplitView(columnVisibility: .constant(.all)) {
                    sidebar
                } detail: {
                    SonosSettingsView()
                        .frame(minWidth: 380)
                        .navigationTitle("Sonos")
                        .toolbar {
                            detailToolbarSpacer
                        }
                }
            }
        }
        .onAppear {
            if appModel.settingsSelection == nil {
                appModel.settingsSelection = .accounts
            }
            if appModel.accountsSelection == nil {
                appModel.accountsSelection =
                    accounts.accounts.first.map { .account($0.id) } ?? .add
            }
        }
    }

    private var sidebar: some View {
        @Bindable var appModel = appModel

        return List(selection: $appModel.settingsSelection) {
            SidebarRow(
                title: "Accounts",
                systemImage: "person.crop.circle",
                iconCenterX: $sidebarIconCenterX
            )
            .tag(SettingsSelection.accounts)
            SidebarRow(
                title: "Sonos",
                systemImage: "hifispeaker.2",
                iconCenterX: $sidebarIconCenterX
            )
            .tag(SettingsSelection.sonos)
        }
        .listStyle(.sidebar)
        .toolbar(removing: .sidebarToggle)
        .navigationSplitViewColumnWidth(160)
    }

    @ToolbarContentBuilder
    private var detailToolbarSpacer: some ToolbarContent {
        if #available(macOS 26.0, iOS 26.0, *) {
            ToolbarSpacer(.flexible)
        } else {
            ToolbarItem {
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var accountDetail: some View {
        switch appModel.accountsSelection {
        case .account(let id) where accounts.account(id) != nil:
            AccountDetailView(accountID: id)
                .settingsDetailToolbar(title: "Account")
                .id(id)
        case .add:
            AddAccountView()
        default:
            ContentUnavailableView(
                "No Account Selected",
                systemImage: "person.crop.circle"
            )
        }
    }
}

private struct AccountsContentColumn: View {
    @Environment(TidalSwiftAppModel.self) private var appModel
    @Environment(AccountStore.self) private var accounts

    var body: some View {
        @Bindable var appModel = appModel

        List(selection: $appModel.accountsSelection) {
            ForEach(accounts.accounts) { account in
                SettingsAccountRow(account: account)
                    .tag(AccountsSelection.account(account.id))
            }
        }
        .listStyle(.inset)
    }
}

private struct SettingsAccountRow: View {
    let account: StreamingAccount

    var body: some View {
        HStack(spacing: Inline.spacing * 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text(account.displayName)
                    .lineLimit(1)
                Text(
                    StreamingProviders.provider(for: account.provider)?
                        .descriptor.displayName ?? account.provider.rawValue
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}
