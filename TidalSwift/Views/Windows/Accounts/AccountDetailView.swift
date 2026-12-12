import SwiftUI
import TidalSwiftLib

struct AccountDetailView: View {
    let accountID: StreamingAccount.ID

    @Environment(TidalSwiftAppModel.self) private var appModel

    @State private var model: (any AccountModel)?

    private var tidalModel: TidalAccountModel? {
        model as? TidalAccountModel
    }

    var body: some View {
        Group {
            if let account = appModel.accounts.account(accountID) {
                let descriptor = StreamingProviders.provider(for: account.provider)?.descriptor
                AccountDetailContent(
                    account: account,
                    showsDownloads: descriptor?.capabilities.contains(.downloads) ?? false,
                    isLocalLibrary: descriptor?.loginMethods.contains(.localAccess) ?? false,
                    downloadFolder: tidalModel?.offline.folderURL,
                    isMovingFolder: tidalModel?.offline.isMovingFolder ?? false,
                    onShowDownloadFolder: showDownloadFolder,
                    onChangeDownloadFolder: changeDownloadFolder,
                    onLogOut: { appModel.removeAccount(accountID) }
                ) {
                    if let model {
                        StreamingAccountSections.view(for: model)
                    }
                }
            }
        }
        .navigationTitle("Account")
        .task(id: accountID) {
            model = appModel.model(for: accountID)
            if model?.info == nil {
                await model?.loadInfo()
            }
        }
    }

    private func showDownloadFolder() {
        #if os(macOS)
            tidalModel?.showDownloadFolder()
        #endif
    }

    private func changeDownloadFolder() {
        #if os(macOS)
            tidalModel?.chooseDownloadFolder()
        #endif
    }
}

struct AccountDetailContent<ServiceSections: View>: View {
    let account: StreamingAccount
    var showsDownloads = true
    var isLocalLibrary = false
    let downloadFolder: URL?
    let isMovingFolder: Bool
    var onShowDownloadFolder: () -> Void = {}
    var onChangeDownloadFolder: () -> Void = {}
    var onLogOut: () -> Void = {}
    @ViewBuilder let serviceSections: ServiceSections

    @State private var confirmsLogout = false

    var body: some View {
        Form {
            serviceSections
            if showsDownloads {
                downloadsSection
            }
            Section {
                Button(isLocalLibrary ? "Detach…" : "Log Out…", role: .destructive) {
                    confirmsLogout = true
                }
            } footer: {
                Text(isLocalLibrary
                    ? "Detaching removes the account and its settings from Tondal. The library itself stays as it is."
                    : "Logging out removes the account, its downloads and its settings from this device.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            isLocalLibrary ? "Detach \(account.displayName)?" : "Log Out of \(account.displayName)?",
            isPresented: $confirmsLogout,
            titleVisibility: .visible
        ) {
            Button(isLocalLibrary ? "Detach" : "Log Out", role: .destructive, action: onLogOut)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(isLocalLibrary
                ? "This removes the account and its settings from Tondal. The library itself stays as it is."
                : "This removes the account, its downloads and its settings from this device.")
        }
    }

    private var downloadsSection: some View {
        Section("Downloads") {
            LabeledContent("Folder") {
                Text(downloadFolder?.path(percentEncoded: false) ?? "–")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            #if os(macOS)
                HStack {
                    Button("Show in Finder", action: onShowDownloadFolder)
                    Button("Change…", action: onChangeDownloadFolder)
                        .disabled(isMovingFolder)
                }
            #endif
        }
    }
}

#Preview("Logged In") {
    AccountDetailContent(
        account: StreamingAccount(provider: .tidal, displayName: "Alex Morgan"),
        downloadFolder: URL(filePath: "/Users/alex/Music/Alex Morgan's Tidal Library", directoryHint: .isDirectory),
        isMovingFolder: false
    ) {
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
    .frame(width: 560, height: 620)
}

#Preview("Logged Out") {
    AccountDetailContent(
        account: StreamingAccount(provider: .tidal, displayName: "Tidal"),
        downloadFolder: URL(filePath: "/Users/alex/Music/Tidal Library", directoryHint: .isDirectory),
        isMovingFolder: false
    ) {
        TidalAccountSectionsContent(info: nil, loginKinds: [])
    }
    .frame(width: 560, height: 620)
}
