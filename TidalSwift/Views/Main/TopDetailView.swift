//
//  MasterDetailView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 20.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import TidalSwiftLib

#if canImport(AppKit)
    import AppKit
#endif

private let logger = Logger(category: "TopDetailView")

struct TopDetailView: View {
    let session: Session
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    #if canImport(AppKit)
        @State private var escapeMonitor: Any?
        @State private var window: NSWindow?
        /// In full screen the window buttons are gone, so the first header needn't make room for them
        @State private var isFullScreen = false
        /// Where the window buttons and the toolbar items next to them end while they lie over the first column,
        /// as measured once the title bar settled. Zero while the sidebar is shown.
        @State private var titlebarControlsEnd: CGFloat = 0
        @State private var titlebarMeasureTask: Task<Void, Never>?
    #endif

    init(session: Session, player: Player) {
        self.session = session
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
                TopView(selection: selectionBinding, session: session)
                    .navigationSplitViewColumnWidth(
                        min: 200,
                        ideal: 230,
                        max: 280
                    )
            } detail: {
                DetailView(session: session, player: player)
                    .environment(
                        \.leadingTitlebarControlsEnd,
                        leadingTitlebarControlsEnd
                    )
                    .frame(
                        minWidth: 720,
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                    .background(detailBackground)
                    #if os(macOS)
                        // Up into the title bar. Its toolbar hides in full screen, so there too.
                        .ignoresSafeArea(.container, edges: .top)
                    #endif
            }
            #if os(macOS)
                .modifier(HiddenTitleToolbarModifier())
            #endif
            PlayerInfoView(session: session, player: player)
        }
        .frame(minHeight: 540)
        // Also on launch, where the restored song info column loses its mode
        .onChange(of: queueInfo.currentItem, initial: true) { _, newTrack in
            viewState.syncNowPlaying(with: newTrack)
        }
        .onChange(
            of: viewState.stack.last(where: { $0.viewType == .track })?.track
        ) { _, _ in
            viewState.syncNowPlaying(with: queueInfo.currentItem, followsTrack: false)
        }
        #if canImport(AppKit)
            .background {
                WindowReader { newWindow in
                    window = newWindow
                }
            }
            .onChange(of: columnVisibility) { _, _ in
                measureTitlebarControls()
            }
            .onChange(of: viewState.canSnapBack) { _, _ in
                measureTitlebarControls()
            }
            .onChange(of: isFullScreen) { _, _ in
                measureTitlebarControls()
            }
            // Resizing and full screen move or hide the title bar's controls
            .task(id: window.map(ObjectIdentifier.init)) {
                measureTitlebarControls()
                await remeasureTitlebarControls(
                    on: NSWindow.didResizeNotification
                )
            }
            .task(id: window.map(ObjectIdentifier.init)) {
                await remeasureTitlebarControls(
                    on: NSWindow.didEnterFullScreenNotification
                )
            }
            // Switched as the transition starts, so the headers move with it rather than after it
            .task(id: window.map(ObjectIdentifier.init)) {
                isFullScreen = window?.styleMask.contains(.fullScreen) ?? false
                await follow(
                    NSWindow.willEnterFullScreenNotification,
                    isFullScreen: true
                )
            }
            .task(id: window.map(ObjectIdentifier.init)) {
                await follow(
                    NSWindow.willExitFullScreenNotification,
                    isFullScreen: false
                )
            }
            .task(id: window.map(ObjectIdentifier.init)) {
                await remeasureTitlebarControls(
                    on: NSWindow.didExitFullScreenNotification
                )
            }
            .onAppear {
                installEscapeMonitor()
            }
            .onDisappear {
                removeEscapeMonitor()
            }
        #else
            .onKeyPress(.escape) {
                guard viewState.stack.count > 1 else { return .ignored }
                viewState.pop()
                return .handled
            }
        #endif
    }

    /// Zero while the sidebar is shown, which the title bar's controls then lie over, so the header keeps its usual padding
    private var leadingTitlebarControlsEnd: CGFloat {
        #if canImport(AppKit)
            titlebarControlsEnd
        #else
            0
        #endif
    }

    #if canImport(AppKit)
        private func installEscapeMonitor() {
            guard escapeMonitor == nil else { return }
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown)
            { event in
                guard event.keyCode == 53,
                    event.modifierFlags.intersection(
                        .deviceIndependentFlagsMask
                    ).isEmpty,
                    event.window == viewState.window
                        || (viewState.window == nil
                            && event.window == NSApp.keyWindow),
                    event.window?.attachedSheet == nil,
                    viewState.stack.count > 1
                else {
                    return event
                }
                Task { @MainActor in
                    viewState.pop()
                }
                return nil
            }
        }

        private func follow(
            _ name: Notification.Name,
            isFullScreen fullScreen: Bool
        ) async {
            for await notification in NotificationCenter.default.notifications(
                named: name
            ) {
                if (notification.object as? NSWindow) === window {
                    isFullScreen = fullScreen
                }
            }
        }

        private func remeasureTitlebarControls(on name: Notification.Name) async
        {
            for await notification in NotificationCenter.default.notifications(
                named: name
            ) {
                if (notification.object as? NSWindow) === window {
                    measureTitlebarControls()
                }
            }
        }

        /// Waits for the sidebar and the toolbar items to stop moving, then moves the first header along in one animation
        private func measureTitlebarControls() {
            // In case SwiftUI replaced its window delegate since
            if let window {
                FullScreenWindowDelegate.install(on: window)
            }
            titlebarMeasureTask?.cancel()
            titlebarMeasureTask = Task {
                var lastEnd: CGFloat?
                // Settled once two measurements in a row agree, after at most a second
                for _ in 0..<10 {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled else { return }
                    // In full screen the headers sit below the toolbar, so its controls aren't in their way
                    let overlapsHeader =
                        columnVisibility == .detailOnly && !isFullScreen
                    let end =
                        overlapsHeader
                        ? (window?.leadingTitlebarControlsEnd ?? 0) : 0
                    if let lastEnd, abs(end - lastEnd) < 0.5 {
                        break
                    }
                    lastEnd = end
                }
                guard let end = lastEnd, abs(end - titlebarControlsEnd) >= 1
                else { return }
                logger.info("Title bar controls end at \(end)")
                withAnimation(.easeInOut(duration: 0.25)) {
                    titlebarControlsEnd = end
                }
            }
        }

        private func removeEscapeMonitor() {
            if let escapeMonitor {
                NSEvent.removeMonitor(escapeMonitor)
                self.escapeMonitor = nil
            }
        }
    #endif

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

private struct TopView: View {
    @Binding var selection: ViewType?

    let session: Session

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo

    /// Where the rows' icons are centred, in window coordinates, which the search field's lines up with
    @State private var sidebarIconCenterX: CGFloat?

    var body: some View {
        VStack(spacing: 6) {
            SearchField(
                selection: $selection,
                searchTerm: viewState.searchTerm,
                iconCenterX: sidebarIconCenterX
            )
                .padding(.vertical, 4)
                .padding(.horizontal, 12)
                .zIndex(10)
            List(selection: $selection) {
                Section(header: Text("News")) {
                    row("New Releases", systemImage: "sparkles", viewType: .newReleases)
                    row("My Mixes", systemImage: "square.stack", viewType: .myMixes)
                }
                Section(header: Text("Library")) {
                    row("Albums", systemImage: "opticaldisc", viewType: .favoriteAlbums)
                    row("Artists", systemImage: "mic", viewType: .favoriteArtists)
                    row("Playlists", systemImage: "music.note.list", viewType: .favoritePlaylists)
                    row("Tracks", systemImage: "music.note", viewType: .favoriteTracks)
                    row("Videos", systemImage: "film", viewType: .favoriteVideos)
                }
            }
            .listStyle(.sidebar)
        }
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

    private func row(_ title: String, systemImage: String, viewType: ViewType) -> some View {
        SidebarRow(title: title, systemImage: systemImage, iconCenterX: $sidebarIconCenterX)
            .tag(viewType)
            // A click on the view shown already goes back to its first column.
            // The list doesn't report it, as its selection stays the same.
            .simultaneousGesture(
                TapGesture().onEnded {
                    if selection == viewType, viewState.stack.count > 1 {
                        viewState.scrollRequest = ColumnScrollRequest(columnID: nil)
                    }
                }
            )
    }
}

private struct SidebarRow: View {
    let title: String
    let systemImage: String
    @Binding var iconCenterX: CGFloat?

    var body: some View {
        HStack(spacing: 8) {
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
        // The whole row, so a click beside the title is seen as well
        .contentShape(.rect)
    }
}

private enum SearchOption: Int, CaseIterable, Identifiable {
    case catalogue
    case playlists
    case albums
    case tracks
    case videos
    case artists

    /// The favorites a search can filter, in the sidebar's order
    static let collections: [SearchOption] = [
        .albums, .artists, .playlists, .tracks, .videos,
    ]

    var id: Int { rawValue }

    var isCollection: Bool { self != .catalogue }

    var title: String {
        switch self {
        case .catalogue: "Service Catalogue"
        case .playlists: "Playlists"
        case .albums: "Albums"
        case .tracks: "Tracks"
        case .videos: "Videos"
        case .artists: "Artists"
        }
    }

    var systemImage: String {
        switch self {
        case .catalogue: "magnifyingglass"
        case .playlists: "music.note.list"
        case .albums: "opticaldisc"
        case .tracks: "music.note"
        case .videos: "film"
        case .artists: "mic"
        }
    }

    var targetViewType: ViewType {
        switch self {
        case .catalogue: .search
        case .playlists: .favoritePlaylists
        case .albums: .favoriteAlbums
        case .tracks: .favoriteTracks
        case .videos: .favoriteVideos
        case .artists: .favoriteArtists
        }
    }
}

/// Searches the service catalogue, or filters a favorites collection as you type.
///
/// Return searches the catalogue, unless a collection is being filtered, which then stays.
/// The suggestions pick where to search. Choosing another view ends the search.
private struct SearchField: View {
    @Binding var selection: ViewType?

    @Environment(ViewState.self) private var viewState

    @State private var searchTerm: String
    @State private var isFocused = false
    /// Where the last committed search looks
    @State private var activeOption: SearchOption?

    /// Where the sidebar's icons are centred, in window coordinates
    let iconCenterX: CGFloat?

    init(selection: Binding<ViewType?>, searchTerm: String, iconCenterX: CGFloat?) {
        self._selection = selection
        self.iconCenterX = iconCenterX
        self._searchTerm = State(initialValue: searchTerm)
        // A catalogue search restored on launch
        self._activeOption = State(
            initialValue: searchTerm.isEmpty ? nil : .catalogue
        )
    }

    private var trimmedQuery: String {
        searchTerm.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The collection the last committed search filters.
    ///
    /// Choosing another view ends the search, so it's the one shown. This doesn't check `selection`,
    /// which the sidebar changes in a task, after a collection search has already committed.
    private var liveCollection: SearchOption? {
        guard let activeOption, activeOption.isCollection else {
            return nil
        }
        return activeOption
    }

    var body: some View {
        field
            .focusedSceneValue(\.searchFieldFocus, $isFocused)
            .onChange(of: selection) { _, newValue in
                if newValue != activeOption?.targetViewType {
                    isFocused = false
                    endSearch()
                } else if activeOption == .catalogue {
                    // Only now that the results replaced the collection, which would otherwise show unfiltered
                    viewState.collectionFilterText = ""
                } else {
                    // Only now that the collection replaced the results, which would otherwise show an empty search
                    viewState.searchTerm = ""
                    viewState.lastSearchTerm = ""
                }
            }
    }

    /// The system search field. Typing only edits the term, which a submit or a suggestion searches.
    @ViewBuilder private var field: some View {
        #if canImport(AppKit)
            NativeSearchField(
                prompt: "Search",
                text: $searchTerm,
                isFocused: $isFocused,
                suggestions: suggestionSections,
                onSelect: { commitSearch(option: $0) },
                // Without suggestions shown, as for a link
                onSubmit: { commitSearch(option: liveCollection ?? .catalogue) },
                onClear: clearField,
                iconCenterX: iconCenterX
            )
        #else
            TextField("Search", text: $searchTerm)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit {
                    commitSearch(option: liveCollection ?? .catalogue)
                }
        #endif
    }

    #if canImport(AppKit)
        /// Where to search, the service catalogue first, which Return then chooses.
        /// None for a link, which Return opens.
        private func suggestionSections(for text: String) -> [NSSuggestionItemSection<SearchOption>] {
            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty, TidalLink(string: query) == nil else {
                return []
            }
            func item(_ option: SearchOption) -> NSSuggestionItem<SearchOption> {
                var item = NSSuggestionItem(representedValue: option, title: option.title)
                item.image = NSImage(systemSymbolName: option.systemImage, accessibilityDescription: nil)
                return item
            }
            return [
                NSSuggestionItemSection(items: [item(.catalogue)]),
                NSSuggestionItemSection(title: "Collections", items: SearchOption.collections.map(item)),
            ]
        }
    #endif

    private func commitSearch(option: SearchOption) {
        let query = trimmedQuery
        logger.debug("Search Commit (\(option.title)): \(query)")
        isFocused = false
        guard !query.isEmpty else {
            return
        }
        if let link = TidalLink(string: query) {
            // Ending editing writes the typed text back, so clear it afterwards
            Task {
                endSearch()
            }
            viewState.open(link)
            return
        }
        // Before the state changes below, whose observers check it
        activeOption = option
        // The other kind of search is cleared once its page is replaced, see `onChange(of: selection)`
        if option.isCollection {
            viewState.collectionFilterText = query
            if selection != option.targetViewType {
                selection = option.targetViewType
            }
        } else {
            viewState.searchTerm = query
            if selection == .search {
                viewState.clearStack()
                viewState.push(view: TidalSwiftView(viewType: .search))
            } else {
                selection = .search
            }
        }
        // Back to the results, past columns opened from them, once they've loaded
        viewState.scrollRequest = ColumnScrollRequest(columnID: nil)
    }

    /// The clear button: a filtered collection shows everything again,
    /// while the catalogue's results stay until another view is chosen
    private func clearField() {
        searchTerm = ""
        if liveCollection != nil {
            viewState.collectionFilterText = ""
        }
    }

    private func endSearch() {
        searchTerm = ""
        viewState.searchTerm = ""
        viewState.lastSearchTerm = ""
        viewState.collectionFilterText = ""
        activeOption = nil
    }
}

extension FocusedValues {
    @Entry var searchFieldFocus: Binding<Bool>?
}

private struct DetailView: View {
    let session: Session
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo

    /// Custom widths, by the view's ID of their column, so they stay with it while other columns come and go
    @State private var columnWidths: [String: CGFloat] = [:]
    /// The columns as last shown, to tell a column inserted in the middle from one that replaced another
    @State private var shownColumnIDs: [String] = []
    /// Columns inserted in the middle, kept without width until they've loaded and the columns scrolled to them
    @State private var collapsedColumnIDs: Set<String> = []
    @State private var activeDragID: String? = nil
    @State private var activeDragDelta: CGFloat = 0
    @State private var dragStartWidth: CGFloat = 0
    @State private var availableWidth: CGFloat = 800

    init(session: Session, player: Player) {
        self.session = session
        self.player = player
        logger.debug("init DetailView")
    }

    private var placeHolderView: some View {
        HStack {
            VStack {
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
    }

    var body: some View {
        Group {
            if viewState.stack.isEmpty {
                placeHolderView
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(
                            Array(viewState.stack.enumerated()),
                            id: \.element.id
                        ) { index, item in
                            let baseWidth = columnWidth(
                                for: item,
                                availableWidth: availableWidth
                            )
                            let liveWidth =
                                activeDragID == item.id
                                ? max(280, dragStartWidth + activeDragDelta)
                                : baseWidth
                            let isLastColumn = item.id == viewState.stack.last?.id

                            Group {
                                if item.viewType.tier >= 1
                                    && item.loadingState == .loading
                                    && !hasContent(item)
                                {
                                    Color.clear
                                } else if item.loadingState == .loading
                                    && !hasContent(item)
                                {
                                    VStack(spacing: 0) {
                                        // The search shows its term while the results load
                                        if item.viewType == .search {
                                            SearchHeaderBar()
                                        } else {
                                            ColumnHeaderBar(
                                                title: item.displayTitle
                                            )
                                        }
                                        Spacer()
                                        ProgressView()
                                            .controlSize(.regular)
                                        Spacer()
                                    }
                                } else {
                                    columnContent(for: item)
                                }
                            }
                            // Columns find their view by its ID, so they keep it while others are inserted before them
                            .environment(\.columnID, item.id)
                            .environment(\.isFirstColumn, index == 0)
                            .frame(width: liveWidth)
                            .frame(maxHeight: .infinity)
                            // Blank while its space grows, showing once it's almost there
                            .opacity(isCollapsed(item) ? 0 : 1)
                            .animation(.easeIn(duration: 0.35), value: isCollapsed(item))
                            .frame(width: isCollapsed(item) ? 0 : liveWidth, alignment: .leading)
                            .clipped()
                            .id(item.id)

                            ColumnResizeDivider(
                                // The root column can still be resized by its divider, but shows no grabber
                                showsGrabber: index > 0 && isLastColumn,
                                hitZoneWidth: isLastColumn ? 15 : 7,
                                onDragChanged: { delta in
                                    var transaction = Transaction()
                                    transaction.disablesAnimations = true
                                    withTransaction(transaction) {
                                        if activeDragID != item.id {
                                            activeDragID = item.id
                                            dragStartWidth = baseWidth
                                        }
                                        activeDragDelta = delta
                                    }
                                },
                                onDragEnded: { delta in
                                    let finalWidth = max(
                                        280,
                                        dragStartWidth + delta
                                    )
                                    var transaction = Transaction()
                                    transaction.disablesAnimations = true
                                    withTransaction(transaction) {
                                        columnWidths[item.id] = finalWidth
                                        activeDragID = nil
                                        activeDragDelta = 0
                                    }
                                },
                                onReset: {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        columnWidths.removeValue(forKey: item.id)
                                        if activeDragID == item.id {
                                            activeDragID = nil
                                            activeDragDelta = 0
                                        }
                                    }
                                }
                            )
                        }
                    }
                    .scrollTargetLayout()
                    .frame(
                        minWidth: availableWidth,
                        maxHeight: .infinity,
                        alignment: .leading
                    )
                    .onChange(of: viewState.stack.map(\.id), initial: true) { _, ids in
                        collapseInsertedColumns(ids)
                    }
                }
                .modifier(
                    HorizontalColumnScrollModifier(
                        columnIDs: viewState.stack.map(\.id),
                        onScrolled: growCollapsedColumns,
                        loadingStates: viewState.stack.map(\.loadingState),
                        scrollRequest: viewState.scrollRequest
                    )
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(availableWidth - newWidth) > 1 {
                availableWidth = newWidth
            }
        }
        #if canImport(AppKit)
            .onExitCommand {
                if viewState.stack.count > 1 {
                    viewState.pop()
                }
            }
        #endif
    }

    private func columnWidth(for item: TidalSwiftView, availableWidth: CGFloat) -> CGFloat
    {
        if let customWidth = columnWidths[item.id] {
            return customWidth
        }
        if item.viewType == .track {
            // When the album info column hits its 240 pt gate (availableWidth * 0.2 < 240),
            // let the song info column shrink further down to 50% of availableWidth,
            // reserving 32 pt (2 * contentInset) so the album info column + margins fit cleanly on the left.
            return max(
                availableWidth * 0.50,
                min(availableWidth * 0.80, availableWidth - 240) - ColumnLayout
                    .contentInset * 2
            )
        }
        return max(availableWidth * 0.80, 380)
    }

    // MARK: Inserting in the Middle

    /// Without width, as it was inserted in the middle and hasn't grown yet
    private func isCollapsed(_ item: TidalSwiftView) -> Bool {
        collapsedColumnIDs.contains(item.id) || isInsertedInMiddle(item)
    }

    /// New, and before a column that was shown already, as the stack grew.
    /// Columns opened together at the end aren't, as nothing after them moves.
    /// Nor are columns before the one the columns scroll to, as growing after the scroll would push it away.
    /// Checked while the stack is shown for the first time, before `collapseInsertedColumns(_:)` notes it.
    private func isInsertedInMiddle(_ item: TidalSwiftView) -> Bool {
        guard !shownColumnIDs.isEmpty,
            viewState.stack.count > shownColumnIDs.count,
            !shownColumnIDs.contains(item.id),
            let index = viewState.index(ofColumn: item.id),
            index >= scrollTargetIndex ?? 0
        else { return false }
        return viewState.stack[(index + 1)...].contains { shownColumnIDs.contains($0.id) }
    }

    /// Where the columns scroll to on request, which a navigation makes along with changing the stack
    private var scrollTargetIndex: Int? {
        guard let request = viewState.scrollRequest else { return nil }
        guard let columnID = request.columnID else { return 0 }
        return viewState.index(ofColumn: columnID)
    }

    /// A column inserted in the middle loads first, then the columns scroll to it, then its space grows: see `growCollapsedColumns()`
    private func collapseInsertedColumns(_ ids: [String]) {
        for item in viewState.stack where isInsertedInMiddle(item) {
            collapsedColumnIDs.insert(item.id)
            // In case no scroll reports back, as when the request was replaced by another
            let columnID = item.id
            Task {
                try? await Task.sleep(for: .seconds(5))
                if collapsedColumnIDs.contains(columnID) {
                    growCollapsedColumns()
                }
            }
        }
        collapsedColumnIDs.formIntersection(ids)
        shownColumnIDs = ids
    }

    /// Once the columns scrolled, the collapsed ones grow together, as a navigation loads its columns together,
    /// moving the ones after them along
    private func growCollapsedColumns() {
        guard !collapsedColumnIDs.isEmpty else { return }
        withAnimation(.smooth(duration: 0.35)) {
            collapsedColumnIDs.removeAll()
        }
    }

    private func hasContent(_ item: TidalSwiftView) -> Bool {
        item.albums != nil || item.playlists != nil || item.tracks != nil
            || item.videos != nil || item.artists != nil || item.mixes != nil
            || item.folderItems != nil || item.playlistItems != nil
            || item.searchResponse != nil || item.track != nil
    }

    @ViewBuilder
    private func columnContent(for item: TidalSwiftView) -> some View {
        let viewType = item.viewType
        Group {
            // Search
            if viewType == .search {
                SearchView(session: session, player: player)
            }

            // News
            else if viewType == .newReleases {
                NewReleases(session: session, player: player)
            } else if viewType == .myMixes {
                MyMixes(session: session, player: player)
            }

            // Favorites
            else if viewType == .favoritePlaylists
                || viewType == .playlistFolder
            {
                FavoritePlaylists(session: session, player: player)
            } else if viewType == .favoriteAlbums {
                FavoriteAlbums(session: session, player: player)
            } else if viewType == .favoriteTracks {
                FavoriteTracks(session: session, player: player)
            } else if viewType == .favoriteVideos {
                FavoriteVideos(session: session, player: player)
            } else if viewType == .favoriteArtists {
                FavoriteArtists(session: session, player: player)
            }

            // Single Things
            else if viewType == .artist {
                ArtistView(
                    session: session,
                    player: player,
                    viewState: viewState
                )
            } else if viewType == .album {
                AlbumView(session: session, player: player)
            } else if viewType == .playlist {
                PlaylistView(session: session, player: player)
            } else if viewType == .mix {
                MixPlaylistView(session: session, player: player)
            } else if viewType == .track {
                TrackInspectorColumnView(session: session, player: player)
            }
        }
    }
}

private struct ColumnResizeDivider: View {
    var showsGrabber: Bool = false
    var hitZoneWidth: CGFloat = 7
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (CGFloat) -> Void
    let onReset: () -> Void

    @State private var isHovering = false

    var body: some View {
        Divider()
            .overlay(alignment: showsGrabber ? .trailing : .center) {
                ZStack(alignment: showsGrabber ? .trailing : .center) {
                    Color.clear
                        .frame(width: hitZoneWidth)
                    if showsGrabber {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(
                                Color.primary.opacity(isHovering ? 0.38 : 0.18)
                            )
                            .frame(width: 3, height: 28)
                            .padding(.trailing, 3)
                    }
                }
                .contentShape(.rect)
                #if canImport(AppKit)
                    .onHover { hovering in
                        isHovering = hovering
                        if hovering {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                #endif
                .onTapGesture(count: 2) {
                    onReset()
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            onDragChanged(value.translation.width)
                        }
                        .onEnded { value in
                            onDragEnded(value.translation.width)
                        }
                )
            }
    }
}

private struct HorizontalColumnScrollModifier: ViewModifier {
    private struct ScrollTrigger: Equatable {
        let columnIDs: [String]
        let loadingStates: [LoadingState]
        let request: ColumnScrollRequest?
    }

    /// The views' IDs of the columns, which scrolling targets
    let columnIDs: [String]
    /// After scrolling to a column on request
    let onScrolled: () -> Void
    let loadingStates: [LoadingState]
    let scrollRequest: ColumnScrollRequest?

    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var lastHandledRequest: ColumnScrollRequest?
    /// The columns when it last scrolled, as a new last one is scrolled to
    @State private var lastScrolledColumnIDs: [String] = []
    @State private var lastTargetIndex: Int = 0

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .task(
                id: ScrollTrigger(
                    columnIDs: columnIDs,
                    loadingStates: loadingStates,
                    request: scrollRequest
                )
            ) {
                guard !columnIDs.isEmpty else { return }

                let targetIndex: Int
                let anchor: UnitPoint
                let isExplicitRequest: Bool
                if let request = scrollRequest, request != lastHandledRequest,
                    let requestedIndex = request.columnID.map({ columnIDs.lastIndex(of: $0) }) ?? 0
                {
                    targetIndex = requestedIndex
                    anchor =
                        requestedIndex == columnIDs.count - 1 ? .trailing : .leading
                    isExplicitRequest = true
                } else if lastScrolledColumnIDs.count != columnIDs.count
                    || lastScrolledColumnIDs.last != columnIDs.last
                {
                    targetIndex = columnIDs.count - 1
                    anchor = .trailing
                    isExplicitRequest = false
                } else {
                    return
                }

                // Opened in place, as by the arrow keys in a collection, so the columns stay where they are
                if isExplicitRequest, let request = scrollRequest, !request.scrolls {
                    lastHandledRequest = request
                    lastScrolledColumnIDs = columnIDs
                    onScrolled()
                    return
                }

                // Back to the first column, as from the sidebar or the search. It shows its content while it reloads,
                // and stays loading for good when a navigation cancelled its reload, so it isn't waited for.
                let scrollsToStart = isExplicitRequest && scrollRequest?.columnID == nil

                // Wait for the target column's metadata/info to finish loading (ignoring image assets) before scrolling.
                if !scrollsToStart,
                    loadingStates.indices.contains(targetIndex),
                    loadingStates[targetIndex] == .loading
                {
                    return
                }

                await Task.yield()
                guard !Task.isCancelled else { return }

                if isExplicitRequest, let request = scrollRequest {
                    lastHandledRequest = request
                }
                lastScrolledColumnIDs = columnIDs
                let pageDistance = max(1, abs(targetIndex - lastTargetIndex))
                let duration = min(0.8, Double(pageDistance) * 0.55)
                lastTargetIndex = targetIndex

                let targetID = columnIDs[targetIndex]
                withAnimation(.easeOut(duration: duration)) {
                    if scrollsToStart {
                        // To the first column by its ID, a column already partly visible stays where it is
                        scrollPosition.scrollTo(edge: .leading)
                    } else {
                        scrollPosition.scrollTo(id: targetID, anchor: anchor)
                    }
                } completion: {
                    if isExplicitRequest {
                        onScrolled()
                    }
                }
            }
    }
}
