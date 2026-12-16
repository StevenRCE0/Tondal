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
                let descriptor = StreamingProviders.provider(
                    for: account.provider
                )?.descriptor
                let isLocalLibrary =
                    descriptor?.loginMethods.contains(.localAccess) ?? false
                let hasHiResLogin =
                    tidalModel?.loginInfo.loginKinds.contains(.pkce)
                    ?? (account.provider != .tidal)
                AccountDetailContent(
                    account: account,
                    showsDownloads: descriptor?.capabilities.contains(
                        .downloads
                    ) ?? false,
                    showsAudioQuality: !isLocalLibrary,
                    supportsSpatialAudio: descriptor?.capabilities.contains(
                        .spatialAudio
                    ) ?? false,
                    hasHiResLogin: hasHiResLogin,
                    isLocalLibrary: isLocalLibrary,
                    audioQuality: appModel.audioQuality(for: accountID),
                    preferDolbyAtmos: appModel.preferDolbyAtmos(for: accountID),
                    offlineAudioQuality: appModel.offlineAudioQuality,
                    offlinePreferDolbyAtmos: appModel.offlinePreferDolbyAtmos,
                    downloadFolder: tidalModel?.offline.folderURL,
                    isDefaultFolder: tidalModel?.offline.isDefaultFolder
                        ?? true,
                    isMovingFolder: tidalModel?.offline.isMovingFolder ?? false,
                    onAudioQualityChange: {
                        appModel.setAudioQuality($0, for: accountID)
                    },
                    onPreferDolbyAtmosChange: {
                        appModel.setPreferDolbyAtmos($0, for: accountID)
                    },
                    onOfflineAudioQualityChange: {
                        appModel.setOfflineAudioQuality($0)
                    },
                    onOfflinePreferDolbyAtmosChange: { _ in
                        appModel.toggleOfflinePreferDolbyAtmos()
                    },
                    onShowDownloadFolder: showDownloadFolder,
                    onChangeDownloadFolder: changeDownloadFolder,
                    onMoveDownloadsToDefault: moveDownloadsToDefault,
                    onRemoveAllDownloads: removeAllDownloads,
                    onLogOut: { appModel.removeAccount(accountID) }
                ) {
                    if let model {
                        StreamingAccountSections.view(for: model)
                    }
                }
            }
        }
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

    private func moveDownloadsToDefault() {
        if let tidalModel {
            tidalModel.moveDownloads(to: tidalModel.offline.defaultFolder.url)
        }
    }

    private func removeAllDownloads() {
        tidalModel?.removeAllOfflineContent()
    }
}

struct AccountDetailContent<ServiceSections: View>: View {
    let account: StreamingAccount
    var showsDownloads = true
    var showsAudioQuality = true
    var supportsSpatialAudio = true
    var hasHiResLogin = true
    var isLocalLibrary = false
    var audioQuality: AudioQuality = .high
    var preferDolbyAtmos = false
    var offlineAudioQuality: AudioQuality = .high
    var offlinePreferDolbyAtmos = false
    let downloadFolder: URL?
    var isDefaultFolder = true
    let isMovingFolder: Bool
    var onAudioQualityChange: (AudioQuality) -> Void = { _ in }
    var onPreferDolbyAtmosChange: (Bool) -> Void = { _ in }
    var onOfflineAudioQualityChange: (AudioQuality) -> Void = { _ in }
    var onOfflinePreferDolbyAtmosChange: (Bool) -> Void = { _ in }
    var onShowDownloadFolder: () -> Void = {}
    var onChangeDownloadFolder: () -> Void = {}
    var onMoveDownloadsToDefault: () -> Void = {}
    var onRemoveAllDownloads: () -> Void = {}
    var onLogOut: () -> Void = {}
    @ViewBuilder let serviceSections: ServiceSections

    @State private var confirmsLogout = false
    @State private var confirmsRemoveDownloads = false

    var body: some View {
        Form {
            serviceSections
            if showsDownloads {
                downloadsSection
            }
            if showsAudioQuality {
                audioQualitySection
            }
            Section {
                Button(
                    isLocalLibrary ? "Detach…" : "Log Out…",
                    role: .destructive
                ) {
                    confirmsLogout = true
                }
                .tint(.red)
            } footer: {
                Text(
                    isLocalLibrary
                        ? "Detaching removes the account and its settings from Tondal. The library itself stays as it is."
                        : "Logging out removes the account, its downloads and its settings from this device."
                )
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            isLocalLibrary
                ? "Detach \(account.displayName)?"
                : "Log Out of \(account.displayName)?",
            isPresented: $confirmsLogout,
            titleVisibility: .visible
        ) {
            Button(
                isLocalLibrary ? "Detach" : "Log Out",
                role: .destructive,
                action: onLogOut
            )
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                isLocalLibrary
                    ? "This removes the account and its settings from Tondal. The library itself stays as it is."
                    : "This removes the account, its downloads and its settings from this device."
            )
        }
        .confirmationDialog(
            "Remove All Downloads?",
            isPresented: $confirmsRemoveDownloads,
            titleVisibility: .visible
        ) {
            Button(
                "Remove All Downloads",
                role: .destructive,
                action: onRemoveAllDownloads
            )
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "This removes all downloaded audio files and cached offline data for \(account.displayName)."
            )
        }
    }

    private var audioQualitySection: some View {
        Section("Audio Quality") {
            Picker(
                "Streaming Quality",
                selection: Binding(
                    get: { audioQuality },
                    set: { onAudioQualityChange($0) }
                )
            ) {
                qualityOptions
            }

            if supportsSpatialAudio {
                Toggle(
                    "Prefer Dolby Atmos",
                    isOn: Binding(
                        get: { preferDolbyAtmos },
                        set: { onPreferDolbyAtmosChange($0) }
                    )
                )
            }
        }
    }

    private var downloadsSection: some View {
        Section("Downloads") {
            Picker(
                "Download Quality",
                selection: Binding(
                    get: { offlineAudioQuality },
                    set: { onOfflineAudioQualityChange($0) }
                )
            ) {
                qualityOptions
            }

            if supportsSpatialAudio {
                Toggle(
                    "Prefer Dolby Atmos",
                    isOn: Binding(
                        get: { offlinePreferDolbyAtmos },
                        set: { onOfflinePreferDolbyAtmosChange($0) }
                    )
                )
            }

            #if os(macOS)
                LabeledContent("Folder") {
                    Button(
                        "Show in Finder",
                        systemImage: "magnifyingglass.circle.fill"
                    ) {
                        onShowDownloadFolder()
                    }
                    .buttonStyle(.plain)
                    .labelStyle(.iconOnly)

                    Text(downloadFolder?.path(percentEncoded: false) ?? "–")
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Menu {
                        Button("Change…") {
                            onChangeDownloadFolder()
                        }
                        .disabled(isMovingFolder)
                        Button("Move Back to Default Folder") {
                            onMoveDownloadsToDefault()
                        }
                        .disabled(isDefaultFolder || isMovingFolder)
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .tint(.secondary)
                    .fixedSize()
                    .help("More")
                    .accessibilityLabel("More download folder settings")
                }
            #endif

            Button("Remove All Downloads…", role: .destructive) {
                confirmsRemoveDownloads = true
            }
            .tint(.red)
        }
    }

    @ViewBuilder
    private var qualityOptions: some View {
        Text("Low (96 kbps)").tag(AudioQuality.low)
            .disabled(!hasHiResLogin)
        Text("Low (320 kbps)").tag(AudioQuality.medium)
            .disabled(!hasHiResLogin)
        Text("High (Lossless)").tag(AudioQuality.high)
        Text("Max (Hi-Res Lossless)").tag(AudioQuality.max)
            .disabled(!hasHiResLogin)
    }
}

#Preview("Logged In") {
    AccountDetailContent(
        account: StreamingAccount(provider: .tidal, displayName: "Alex Morgan"),
        downloadFolder: URL(
            filePath: "/Users/alex/Music/Alex Morgan's Tidal Library",
            directoryHint: .isDirectory
        ),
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
        downloadFolder: URL(
            filePath: "/Users/alex/Music/Tidal Library",
            directoryHint: .isDirectory
        ),
        isMovingFolder: false
    ) {
        TidalAccountSectionsContent(info: nil, loginKinds: [])
    }
    .frame(width: 560, height: 620)
}
