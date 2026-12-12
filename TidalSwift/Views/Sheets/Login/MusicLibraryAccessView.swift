#if os(macOS)
import SwiftUI

struct MusicLibraryAccessView: View {
    let service: MusicLibraryStreamingService
    let onSuccess: () -> Void

    @State private var isConnecting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: Sheet.itemSpacing) {
            Image(systemName: service.descriptor.iconSystemName)
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("Tondal shows the songs of your Music library that are stored as files on this Mac, such as purchases and imports. Songs only in iCloud and Apple Music downloads, which are copy-protected, are left out. The library stays as it is.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                connect()
            } label: {
                if isConnecting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text("Use Music Library")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isConnecting)
        }
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity)
    }

    private func connect() {
        isConnecting = true
        errorMessage = nil
        Task {
            do {
                try await service.connect()
                onSuccess()
            } catch {
                errorMessage = error.localizedDescription
            }
            isConnecting = false
        }
    }
}

#Preview {
    MusicLibraryAccessView(service: MusicLibraryStreamingService(credentials: AccountCredentials(accountID: UUID())), onSuccess: {})
        .padding()
        .frame(width: 480, height: 320)
}
#endif
