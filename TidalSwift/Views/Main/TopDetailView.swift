import SwiftUI

struct TopDetailView: View {
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(AccountBrowser.self) private var accountModel
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var titlebarControlsEnd: CGFloat = 0

    init(player: Player) {
        self.player = player
    }

    var body: some View {
        let selectionBinding = Binding<ViewType?>(
            get: {
                viewState.stack.first?.viewType
                    ?? viewState.stack.last?.viewType
            },
            set: { newValue in
                guard newValue != viewState.stack.first?.viewType else {
                    return
                }
                Task {
                    viewState.clearStack()
                    if let viewType = newValue {
                        viewState.push(view: TidalSwiftView(viewType: viewType))
                    }
                }
            }
        )
        return VStack(spacing: 0) {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                TopView(selection: selectionBinding, player: player)
                    .navigationSplitViewColumnWidth(
                        min: 200,
                        ideal: 230,
                        max: 280
                    )
            } detail: {
                DetailView(player: player)
                    .environment(
                        \.leadingTitlebarControlsEnd,
                        titlebarControlsEnd
                    )
                    .frame(
                        minWidth: 720,
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                    .background(detailBackground)
                    #if os(macOS)
                        .ignoresSafeArea(.container, edges: .top)
                    #endif
            }
            #if os(macOS)
                .modifier(HiddenTitleToolbarModifier())
            #endif
            PlayerInfoView(player: player)
        }
        .frame(minHeight: 540)
        .onChange(of: queueInfo.currentItem, initial: true) { _, newItem in
            guard accountModel.ownsPlayer else { return }
            viewState.syncNowPlaying(with: newItem)
        }
        .onChange(
            of: viewState.stack.last(where: { $0.viewType == .track })?.track
        ) { _, _ in
            guard accountModel.ownsPlayer else { return }
            viewState.syncNowPlaying(with: queueInfo.currentItem, followsTrack: false)
        }
        .tracksTitlebarControls(columnVisibility: columnVisibility, end: $titlebarControlsEnd)
        .popsColumnOnEscape()
    }

    private var detailBackground: some ShapeStyle {
        #if canImport(AppKit)
            Color(nsColor: .textBackgroundColor)
        #else
            Color(.systemBackground)
        #endif
    }
}

#if os(macOS)
    private struct HiddenTitleToolbarModifier: ViewModifier {
        func body(content: Content) -> some View {
            content
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
    }
#endif
