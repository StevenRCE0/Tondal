import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

struct QRCodeLoginView: View {
    let service: any StreamingService
    let onSuccess: () -> Void

    @State private var loginURL: URL?
    @State private var isScanned = false
    @State private var errorMessage: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: Sheet.itemSpacing) {
            Text(instructions)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            QRCodeImage(url: loginURL)
                .opacity(isScanned ? 0.3 : 1)
                .overlay {
                    if isScanned {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.green)
                    }
                }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") {
                    attempt += 1
                }
            }
        }
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity)
        .task(id: attempt) {
            await runLogin()
        }
    }

    private var instructions: String {
        if isScanned {
            "Confirm the login in the \(service.descriptor.displayName) app on your phone."
        } else {
            "Scan the code with the \(service.descriptor.displayName) app on your phone."
        }
    }

    private func runLogin() async {
        loginURL = nil
        isScanned = false
        errorMessage = nil
        for await state in service.startDeviceLogin() {
            switch state {
            case .waiting:
                break
            case .pending(let url, _):
                loginURL = url
                isScanned = false
            case .scanned:
                isScanned = true
            case .success:
                onSuccess()
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct QRCodeImage: View {
    let url: URL?

    private static let side: CGFloat = 200

    var body: some View {
        Group {
            if let image = url.flatMap(Self.image(for:)) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(Sheet.itemSpacing)
                    .background(.white, in: RoundedRectangle(cornerRadius: Sheet.cornerRadius))
            } else {
                ProgressView()
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityLabel("Login QR Code")
    }

    private static func image(for url: URL) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}

#Preview {
    QRCodeLoginView(service: NeteaseStreamingService(credentials: AccountCredentials(accountID: UUID())), onSuccess: {})
        .padding()
        .frame(width: 480, height: 360)
}
