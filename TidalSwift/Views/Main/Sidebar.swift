import SwiftUI

private enum SidebarSelection: Hashable {
    case view(ViewType)
    case playlist(MediaID)
}

struct TopView: View {
    @Binding var selection: ViewType?

    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(LibraryState.self) private var library
    @Environment(AccountBrowser.self) private var browser

    @State private var sidebarIconCenterX: CGFloat?
    @State private var isToolbarHidden = false
    @AppStorage("SidebarPlaylistsExpanded") private var isPlaylistsExpanded = true

    private var sidebarSelection: Binding<SidebarSelection?> {
        Binding(
            get: {
                if let root = viewState.stack.first, root.viewType == .playlist, let id = root.playlist?.id {
                    return .playlist(id)
                }
                return selection.map(SidebarSelection.view)
            },
            set: { newValue in
                switch newValue {
                case let .view(viewType):
                    selection = viewType
                case let .playlist(id):
                    if let playlist = library.playlists.first(where: { $0.id == id }) {
                        open(playlist)
                    }
                case nil:
                    selection = nil
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: Sidebar.spacing) {
            SearchField(
                selection: $selection,
                searchTerm: viewState.searchTerm,
                iconCenterX: sidebarIconCenterX
            )
                .padding(.vertical, isToolbarHidden ? 0 : Sidebar.verticalPadding)
                .padding(.horizontal, Sidebar.horizontalPadding)
                .frame(height: isToolbarHidden ? Column.headerHeight : nil)
                .zIndex(10)
            List(selection: sidebarSelection) {
                if browser.supports(.newReleases) || browser.supports(.mixes) {
                    Section(header: Text("News")) {
                        if browser.supports(.newReleases) {
                            row("New Releases", systemImage: "sparkles", viewType: .newReleases)
                        }
                        if browser.supports(.mixes) {
                            row("My Mixes", systemImage: "square.stack", viewType: .myMixes)
                        }
                    }
                }
                Section(header: Text("Library")) {
                    row("Albums", systemImage: "opticaldisc", viewType: .libraryAlbums)
                    row("Artists", systemImage: "mic", viewType: .libraryArtists)
                    row("Playlists", systemImage: "music.note.list", viewType: .libraryPlaylists)
                    row("Tracks", systemImage: "music.note", viewType: .libraryTracks)
                    if browser.supports(.videos) {
                        row("Videos", systemImage: "film", viewType: .libraryVideos)
                    }
                }
                if !library.playlists.isEmpty {
                    Section("Playlists", isExpanded: $isPlaylistsExpanded) {
                        ForEach(library.playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollEdgeDivider()
        }
        #if os(macOS)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.top
        } action: { top in
            isToolbarHidden = top < 1
        }
        #endif
        .toolbar {
            if viewState.canSnapBack {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        viewState.snapBack()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .help("Back to \(viewState.snapBackTitle)")
                }
            }
        }
    }

    private func playlistRow(_ playlist: MediaPlaylist) -> some View {
        SidebarRow(title: playlist.title, systemImage: "music.note.list", iconCenterX: $sidebarIconCenterX)
            .tag(SidebarSelection.playlist(playlist.id))
            .help(playlist.title)
            .contextMenu {
                PlaylistContextMenu(playlist: playlist, player: player)
            }
    }

    private func open(_ playlist: MediaPlaylist) {
        guard viewState.stack.first?.playlist?.id != playlist.id else { return }
        Task {
            viewState.clearStack()
            viewState.push(view: TidalSwiftView(viewType: .playlist, playlist: playlist))
        }
    }

    private func row(_ title: String, systemImage: String, viewType: ViewType) -> some View {
        SidebarRow(title: title, systemImage: systemImage, iconCenterX: $sidebarIconCenterX)
            .tag(SidebarSelection.view(viewType))
            .simultaneousGesture(
                TapGesture().onEnded {
                    if selection == viewType, viewState.stack.count > 1 {
                        viewState.scrollRequest = ColumnScrollRequest(columnID: nil)
                    }
                }
            )
    }
}

struct SidebarRow: View {
    let title: String
    let systemImage: String
    @Binding var iconCenterX: CGFloat?

    var body: some View {
        HStack(spacing: ListRow.iconSpacing) {
            Image(systemName: systemImage)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .center)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).midX
                } action: { centerX in
                    iconCenterX = centerX
                }
            Text(title)
            Spacer(minLength: 4)
        }
        .contentShape(.rect)
    }
}
