import SwiftUI
import TidalSwiftLib

struct TidalLoginView: View {
    let session: Session
    let onSuccess: () -> Void

    var body: some View {
        VStack(spacing: Sheet.contentSpacing) {
            HStack(alignment: .top, spacing: Sheet.contentSpacing) {
                ForEach(LoginKind.allCases, id: \.self) { kind in
                    TidalLoginCard(
                        kind: kind,
                        session: session,
                        onSuccess: onSuccess
                    )
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Text(
                "After logging in, you can add the other login to get both Hi-Res and Dolby Atmos."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Spacer()

            DisclosureGroup("Advanced") {
                RefreshTokenLogin(session: session, onSuccess: onSuccess)
            }
        }
        .textFieldStyle(RoundedBorderTextFieldStyle())
    }
}

#Preview {
    TidalLoginView(
        session: Session(
            config: Config(accessToken: "", refreshToken: "", clientID: ""),
            credentialStore: PreviewCredentialStore()
        ),
        onSuccess: {}
    )
    .padding(Sheet.sectionSpacing)
    .frame(width: 640)
}

private nonisolated struct PreviewCredentialStore: CredentialStore {
    func credentials(for slot: CredentialSlot) throws -> Data? { nil }
    func saveCredentials(_ data: Data, for slot: CredentialSlot) throws {}
    func deleteCredentials(for slot: CredentialSlot) throws {}
}
