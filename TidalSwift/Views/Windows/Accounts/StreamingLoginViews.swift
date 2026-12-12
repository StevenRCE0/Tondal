import SwiftUI

struct StreamingLoginView {
    private let make: (any StreamingService, @escaping () -> Void) -> AnyView?

    init<Service: StreamingService, Content: View>(
        for service: Service.Type,
        @ViewBuilder content: @escaping (Service, @escaping () -> Void) -> Content
    ) {
        make = { service, onSuccess in
            (service as? Service).map { AnyView(content($0, onSuccess)) }
        }
    }

    func view(for service: any StreamingService, onSuccess: @escaping () -> Void) -> AnyView? {
        make(service, onSuccess)
    }
}

enum StreamingLoginViews {
    static let all: [StreamingProviderID: StreamingLoginView] = {
        var views: [StreamingProviderID: StreamingLoginView] = [
            .tidal: StreamingLoginView(for: TidalStreamingService.self) { service, onSuccess in
                TidalLoginView(session: service.session, onSuccess: onSuccess)
            },
            .netease: StreamingLoginView(for: NeteaseStreamingService.self) { service, onSuccess in
                QRCodeLoginView(service: service, onSuccess: onSuccess)
            },
        ]
        #if os(macOS)
            views[.musicLibrary] = StreamingLoginView(for: MusicLibraryStreamingService.self) { service, onSuccess in
                MusicLibraryAccessView(service: service, onSuccess: onSuccess)
            }
        #endif
        return views
    }()

    @ViewBuilder
    static func view(for service: any StreamingService, onSuccess: @escaping () -> Void) -> some View {
        if let view = all[service.providerID]?.view(for: service, onSuccess: onSuccess) {
            view
        } else {
            ContentUnavailableView(
                "Can't Log In",
                systemImage: "exclamationmark.triangle",
                description: Text("Tondal can't log in to \(service.descriptor.displayName) yet.")
            )
        }
    }
}
