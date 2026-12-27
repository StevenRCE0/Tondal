import SwiftUI

struct StreamingAccountSection {
    private let make: (any AccountModel) -> AnyView?

    init<Model: AccountModel, Content: View>(
        for model: Model.Type,
        @ViewBuilder content: @escaping (Model) -> Content
    ) {
        make = { model in
            (model as? Model).map { AnyView(content($0)) }
        }
    }

    func view(for model: any AccountModel) -> AnyView? {
        make(model)
    }
}

enum StreamingAccountSections {
    static let all: [StreamingProviderID: StreamingAccountSection] = {
        var sections: [StreamingProviderID: StreamingAccountSection] = [
            .tidal: StreamingAccountSection(for: TidalAccountModel.self) { model in
                TidalAccountSections(model: model)
            },
        ]
        #if os(macOS)
            sections[.musicLibrary] = StreamingAccountSection(for: ServiceAccountModel<MusicLibraryStreamingService>.self) { model in
                MusicLibraryAccountSections(model: model)
            }
        #endif
        return sections
    }()

    @ViewBuilder
    static func view(for model: any AccountModel) -> some View {
        if let view = all[model.providerID]?.view(for: model) {
            view
        } else {
            ServiceAccountSections(model: model)
        }
    }
}

struct ServiceAccountSections: View {
    let model: any AccountModel

    @State private var isLoggingIn = false

    var body: some View {
        ServiceAccountSectionsContent(
            info: model.info,
            isLoggedIn: model.isLoggedIn,
            onLogIn: { isLoggingIn = true }
        )
        .sheet(isPresented: $isLoggingIn) {
            NavigationStack {
                ScrollView {
                    StreamingLoginViews.view(for: model.service, onSuccess: finishLogin)
                        .padding()
                }
                .navigationTitle("Log In to \(model.service.descriptor.displayName)")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            isLoggingIn = false
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                }
            }
            #if os(macOS)
                .frame(minWidth: 440, idealWidth: 480, minHeight: 360)
            #endif
        }
    }

    private func finishLogin() {
        isLoggingIn = false
        Task {
            await model.finishLogin()
        }
    }
}

struct ServiceAccountSectionsContent: View {
    let info: MediaAccount?
    let isLoggedIn: Bool
    var onLogIn: () -> Void = {}

    var body: some View {
        Section("Information") {
            if let info {
                LabeledContent("Name", value: info.displayName)
                LabeledContent("Email", value: info.email ?? "–")
                LabeledContent("Country", value: info.countryCode ?? "–")
                LabeledContent("Plan", value: info.subscription ?? "–")
            } else if !isLoggedIn {
                LabeledContent("Not logged in") {
                    Button("Log In…", action: onLogIn)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

#Preview {
    Form {
        ServiceAccountSectionsContent(
            info: MediaAccount(
                id: "123456",
                displayName: "Alex Morgan",
                countryCode: "CN",
                subscription: "Black Vinyl VIP"
            ),
            isLoggedIn: true
        )
    }
    .formStyle(.grouped)
    .frame(width: 560, height: 300)
}
