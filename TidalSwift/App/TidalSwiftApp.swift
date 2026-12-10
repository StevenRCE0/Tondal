//
//  AppDelegate.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 16.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import TidalSwiftLib
import WebKit

private let logger = Logger(category: "TidalSwiftApp")

@main
struct TidalSwiftApp: App {
    @State private var appModel = TidalSwiftAppModel()
    @Environment(\.scenePhase) private var scenePhase
    #if canImport(AppKit)
        @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    #endif

    var body: some Scene {
        WindowGroup("TidalSwift") {
            ContentView(
                loginInfo: appModel.loginInfo,
                playlistEditingValues: appModel.playlistEditingValues,
                viewState: appModel.viewState,
                sortingState: appModel.sortingState,
                session: appModel.session,
                player: appModel.player
            )
            .environment(appModel)
            .environment(appModel.streaming)
            .environment(appModel.offline)
            .environment(appModel.favoritesState)
            .onAppear {
                #if canImport(AppKit)
                    appDelegate.appModel = appModel
                #endif
                appModel.startupIfNeeded()
            }
            .onChange(of: scenePhase) { _, newValue in
                if newValue == .active {
                    Task {
                        await appModel.refreshSessionIfNeeded()
                        // Picks up favorites changed in other apps
                        appModel.favoritesState.refresh()
                    }
                } else {
                    appModel.saveState()
                }
            }
            .confirmationDialog(
                "Log Out?",
                isPresented: $appModel.confirmsLogout,
                titleVisibility: .visible
            ) {
                Button("Log Out", role: .destructive) {
                    appModel.logout()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "This removes your logins, all downloads and TidalSwift's settings from this Mac."
                )
            }
            .confirmationDialog(
                "Remove All Downloads?",
                isPresented: $appModel.confirmsOfflineRemoval,
                titleVisibility: .visible
            ) {
                Button("Remove All Downloads", role: .destructive) {
                    appModel.removeAllOfflineContent()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "This deletes all downloaded tracks, albums, playlists and videos from this Mac and stops downloading your favorites."
                )
            }
            .alert(
                isPresented: Binding(
                    get: { appModel.downloadFolderProblem != nil },
                    set: { if !$0 { appModel.downloadFolderProblem = nil } }
                ),
                error: appModel.downloadFolderProblem
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { problem in
                Text(problem.recoverySuggestion ?? "")
            }
            #if os(macOS)
                .background(
                    WindowAccessor { window in
                        appDelegate.reenterFullScreenIfRestored(window)
                    }
                )
            #endif
        }
        .commands {
            TidalSwiftCommands(appModel: appModel)
        }
        #if os(macOS)
            .windowStyle(.hiddenTitleBar)
        #endif
    }
}
#if canImport(AppKit)
struct WindowAccessor: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                onWindow(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Holds a block-based observer's token on the main actor, so the block can remove its own observer
private final class ObserverToken {
    var observer: NSObjectProtocol?
}

final class AppDelegate: NSObject, NSApplicationDelegate,
                         NSMenuItemValidation
{
    weak var appModel: TidalSwiftAppModel? {
        didSet {
            openPendingURLs()
        }
    }
    /// Links that launched the app, which wait for its window to hand over the app model
    private var pendingURLs: [URL] = []
    private var shouldRestoreFullScreen = false

        /// AppKit restores a window into full screen before SwiftUI's views exist, and asks its delegate how then.
        /// Watching all windows from the start puts the full screen delegate in place before that.
    func applicationWillFinishLaunching(_ notification: Notification) {
        // The app has one main window, so the View menu shows no Show Tab Bar or Show All Tabs
        NSWindow.allowsAutomaticWindowTabbing = false
        for name in [
            NSWindow.didUpdateNotification,
            NSWindow.willEnterFullScreenNotification,
        ] {
            NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { notification in
                guard let window = notification.object as? NSWindow else { return }
                MainActor.assumeIsolated {
                    guard window.toolbar != nil else { return }
                    FullScreenWindowDelegate.install(on: window)
                }
            }
        }
    }

    func application(
        _ app: NSApplication,
        willEncodeRestorableState coder: NSCoder
    ) {
        let isFullScreen =
        app.windows.first { $0.toolbar != nil }?.styleMask.contains(
            .fullScreen
        ) ?? false
        coder.encode(isFullScreen, forKey: "TidalSwift.wasFullScreen")
    }

    func application(
        _ app: NSApplication,
        didDecodeRestorableState coder: NSCoder
    ) {
        shouldRestoreFullScreen = coder.decodeBool(
            forKey: "TidalSwift.wasFullScreen"
        )
    }

    @MainActor
    func reenterFullScreenIfRestored(_ window: NSWindow) {
            // Case 1: AppKit already restored the window straight into full screen before SwiftUI mounted
        if window.styleMask.contains(.fullScreen) {
            shouldRestoreFullScreen = false
            let exitObserver = ObserverToken()
            exitObserver.observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didExitFullScreenNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    if let observer = exitObserver.observer {
                        NotificationCenter.default.removeObserver(observer)
                    }
                    window.toggleFullScreen(nil)
                }
            }
            window.toggleFullScreen(nil)
            return
        }

            // Case 2: Decoded full-screen flag without entering full screen yet
        if shouldRestoreFullScreen {
            shouldRestoreFullScreen = false
            window.toggleFullScreen(nil)
        }
    }

        // Copy and Paste reach the app delegate at the end of the responder chain,
        // so they only land here when nothing focused, like a text field, handles them

    /// Links from the widgets and controls. Handled here, SwiftUI doesn't open a new window for each of them.
    func application(_ application: NSApplication, open urls: [URL]) {
        pendingURLs += urls
        openPendingURLs()
    }

    private func openPendingURLs() {
        guard let appModel, !pendingURLs.isEmpty else { return }
        let urls = pendingURLs
        pendingURLs = []
        for url in urls {
            appModel.open(url)
        }
    }

    @objc func copy(_ sender: Any?) {
        guard let url = appModel?.viewState.currentShareUrl else { return }
        Pasteboard.copy(string: url.absoluteString)
    }

    @objc func paste(_ sender: Any?) {
        guard let link = Pasteboard.tidalLink() else { return }
        appModel?.viewState.open(link)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
            case #selector(copy(_:)):
                appModel?.viewState.currentShareUrl != nil
            case #selector(paste(_:)):
                Pasteboard.tidalLink() != nil
            default:
                true
        }
    }

    // MARK: - Dock Menu

    /// Quick actions in the Dock icon's menu, built anew each time it opens, so it shows the player as it is
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let appModel else { return nil }
        let playbackInfo = appModel.player.playbackInfo
        let hasTrack = appModel.hasCurrentTrack
        let menu = NSMenu()
        menu.autoenablesItems = false

        if let track = appModel.player.queueInfo.currentItem {
            let nowPlaying = NSMenuItem(
                title: "\(track.title) – \(track.artists.formArtistString())",
                action: nil,
                keyEquivalent: ""
            )
            nowPlaying.isEnabled = false
            menu.addItem(nowPlaying)
            menu.addItem(.separator())
        }

        menu.addItem(
            dockItem(
                playbackInfo.playing ? "Pause" : "Play",
                action: #selector(dockTogglePlay),
                isEnabled: hasTrack
            )
        )
        menu.addItem(dockItem("Next", action: #selector(dockNext), isEnabled: hasTrack))
        menu.addItem(dockItem("Previous", action: #selector(dockPrevious), isEnabled: hasTrack))
        menu.addItem(.separator())

        let shuffle = dockItem("Shuffle", action: #selector(dockToggleShuffle))
        shuffle.state = playbackInfo.shuffle ? .on : .off
        menu.addItem(shuffle)
        let repeatMenu = NSMenu()
        repeatMenu.autoenablesItems = false
        for (title, repeatState) in [("Off", RepeatState.off), ("All", .all), ("Single", .single)] {
            let item = dockItem(title, action: #selector(dockSetRepeat(_:)))
            item.tag = repeatState.rawValue
            item.state = playbackInfo.repeatState == repeatState ? .on : .off
            repeatMenu.addItem(item)
        }
        let repeatItem = NSMenuItem(title: "Repeat", action: nil, keyEquivalent: "")
        repeatItem.submenu = repeatMenu
        menu.addItem(repeatItem)

        if hasTrack, !appModel.trackIsFavorite {
            menu.addItem(.separator())
            menu.addItem(dockItem("Add to Library", action: #selector(dockAddToLibrary)))
        }
        return menu
    }

    private func dockItem(_ title: String, action: Selector, isEnabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = isEnabled
        return item
    }

    @objc private func dockTogglePlay() {
        appModel?.togglePlay()
    }

    @objc private func dockNext() {
        appModel?.next()
    }

    @objc private func dockPrevious() {
        appModel?.previous()
    }

    @objc private func dockToggleShuffle() {
        appModel?.toggleShuffle()
    }

    @objc private func dockSetRepeat(_ sender: NSMenuItem) {
        guard let repeatState = RepeatState(rawValue: sender.tag) else { return }
        appModel?.setRepeatState(repeatState)
    }

    @objc private func dockAddToLibrary() {
        appModel?.addCurrentTrackToFavorites()
    }
}
#endif

@Observable
final class TidalSwiftAppModel {
    let streaming: StreamingServiceRegistry
    /// For code that doesn't go through `streaming` yet
    let session: Session
    let offline: Offline
    let favoritesState: FavoritesState
    let player: Player
    var viewState: ViewState
    var sortingState: SortingState
    var playlistEditingValues = PlaylistEditingValues()
    let loginInfo = LoginInfo()

    private var didStart = false
    private var isTerminating = false

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var sessionRefreshTask: Task<Void, Never>?

    var trackIsFavorite: Bool {
        player.queueInfo.currentItem.map(favoritesState.contains(track:))
            ?? false
    }

    var albumIsFavorite: Bool {
        player.queueInfo.currentItem.map {
            favoritesState.contains(album: $0.album)
        } ?? false
    }

    /// The menu items ask first, as neither can be undone
    var confirmsLogout = false
    var confirmsOfflineRemoval = false
    /// Why the downloads couldn't move to the folder the user picked
    var downloadFolderProblem: DownloadFolder.Problem?

    // The offline settings are stored with AppStorage, which isn't observable, so the menus read these copies
    private(set) var offlineAudioQuality: AudioQuality
    private(set) var offlinePreferDolbyAtmos: Bool

    var hasCurrentTrack: Bool {
        !player.queueInfo.queue.isEmpty
    }

    init() {
        let keychainService =
            Bundle.main.bundleIdentifier ?? "org.rcex.TidalSwift"
        let streaming = StreamingServiceRegistry.makeDefault(keychainService: keychainService)
        self.streaming = streaming
        session = streaming.tidal.session
        offline = Offline(
            session: session,
            downloadStatus: session.helpers.downloadStatus
        )
        favoritesState = FavoritesState(session: session, streaming: streaming, offline: offline)

        let preferDolbyAtmos = UserDefaults.standard.bool(
            forKey: "preferDolbyAtmos"
        )
        let initialAudioQuality =
            UserDefaults.standard.string(forKey: "audioQuality")
            .flatMap(AudioQuality.init(rawValue:)) ?? .high
        player = Player(
            session: session,
            streaming: streaming,
            offline: offline,
            audioQuality: initialAudioQuality,
            preferDolbyAtmos: preferDolbyAtmos
        )

        viewState = ViewState(
            session: session,
            offline: offline,
            player: player,
            cache: ViewCache()
        )
        sortingState = SortingState()

        offlineAudioQuality = offline.audioQuality
        offlinePreferDolbyAtmos = offline.preferDolbyAtmos
        favoritesState.viewState = viewState
        viewState.favoritesState = favoritesState
    }

    func startupIfNeeded() {
        guard !didStart else { return }
        didStart = true
        startup()
    }

    private func startup() {
        offline.uiRefreshFunc = { [weak self] in
            self?.viewState.refreshCurrentView()
        }

        let loggedIn = session.loadSession()
        logger.debug("Login Succesful: \(loggedIn)")
        loginInfo.showModal = !loggedIn
        loginInfo.loginKinds = loggedIn ? session.loginKinds : []

        if loggedIn {
            restorePlaybackState()
            restoreSortingState()
            restoreViewState()
            Task {
                await refreshSessionIfNeeded(populateVariables: true)
            }
        }

        startSaveLoop()
        startSessionRefreshLoop()
        connectWidgets()
        viewState.refreshCurrentView()

        #if canImport(AppKit)
            registerTerminationBehavior()
            registerCloseLastWindowBehavior()
        #endif

        Task { @MainActor in
            if let data = StateStore.data(for: .viewCache),
                let tempCache = try? JSONDecoder().decode(
                    ViewCache.self,
                    from: data
                )
            {
                viewState.cache = tempCache
            }
        }

        Task {
            // Let initial UI settle before starting heavy TidalSwiftLib JSON-decoding workloads
            try? await Task.sleep(for: .seconds(1))
            if loggedIn {
                favoritesState.refresh()
            }
            try? await Task.sleep(for: .seconds(2))
            await offline.syncAllOfflinePlaylists()
        }
    }

    #if canImport(AppKit)
        private func prepareForTermination() {
            guard !isTerminating else { return }
            isTerminating = true
            saveTask?.cancel()
            closeModals()
            saveState()
            player.prepareForTermination()
        }

        func quit() {
            prepareForTermination()
            NSApp.terminate(nil)
        }

        private func registerTerminationBehavior() {
            // Not an async sequence: its elements arrive after the app has already terminated
            _ = NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                // Safe because the observer asks for delivery on the main queue
                MainActor.assumeIsolated {
                    self?.prepareForTermination()
                }
            }
        }

        private func registerCloseLastWindowBehavior() {
            #if compiler(>=6.4)
            if #available(macOS 27, *) {
                _ = NotificationCenter.default.addObserver(
                    of: NSWindow.self,
                    for: .willClose
                ) { [weak self] message in
                    self?.quitIfLastWindow(closing: message.window)
                }
                return
            }
            #endif
            _ = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let closingWindow = notification.object as? NSWindow
                // Safe because the observer asks for delivery on the main queue
                MainActor.assumeIsolated {
                    self?.quitIfLastWindow(closing: closingWindow)
                }
            }
        }

        private func quitIfLastWindow(closing closingWindow: NSWindow?) {
            guard !isTerminating else { return }
            // The closing window still counts as visible while the notification is
            // being delivered, so ignore it and look for any other visible one
            let hasOtherVisibleWindow = NSApp.windows.contains {
                $0.isVisible && $0 !== closingWindow
            }
            if !hasOtherVisibleWindow {
                quit()
            }
        }
    #endif

    // MARK: Persisting

    private func restorePlaybackState() {
        if let data = StateStore.data(for: .playbackInfo) {
            if let codablePI = try? JSONDecoder().decode(
                CodablePlaybackInfo.self,
                from: data
            ) {
                // In Direct Mode the device's hardware volume is the source of truth, so don't overwrite it at launch
                if !player.audioDeviceManager.usesBitPerfectVolume {
                    player.playbackInfo.volume = codablePI.volume
                }
                player.playbackInfo.shuffle = codablePI.shuffle
                player.playbackInfo.repeatState = codablePI.repeatState
                player.playbackInfo.pauseAfter = codablePI.pauseAfter

                player.queueInfo.nonShuffledQueue = codablePI.nonShuffledQueue
                player.queueInfo.queue = codablePI.queue
                player.queueInfo.history = codablePI.history
                player.queueInfo.maxHistoryItems = codablePI.maxHistoryItems

                player.play(atIndex: codablePI.currentIndex)
                player.pause()
            }
        }
        player.syncVolumeRouting()
    }

    private func restoreSortingState() {
        if let data = UserDefaults.standard.data(forKey: "SortingState") {
            if let codableSS = try? JSONDecoder().decode(
                CodableSortingState.self,
                from: data
            ) {
                sortingState.favoritePlaylistSorting =
                    codableSS.favoritePlaylistSorting
                sortingState.favoritePlaylistReversed =
                    codableSS.favoritePlaylistReversed
                sortingState.favoriteAlbumSorting =
                    codableSS.favoriteAlbumSorting
                sortingState.favoriteAlbumReversed =
                    codableSS.favoriteAlbumReversed
                sortingState.favoriteTrackSorting =
                    codableSS.favoriteTrackSorting
                sortingState.favoriteTrackReversed =
                    codableSS.favoriteTrackReversed
                sortingState.favoriteVideoSorting =
                    codableSS.favoriteVideoSorting
                sortingState.favoriteVideoReversed =
                    codableSS.favoriteVideoReversed
                sortingState.favoriteArtistSorting =
                    codableSS.favoriteArtistSorting
                sortingState.favoriteArtistReversed =
                    codableSS.favoriteArtistReversed
                sortingState.offlinePlaylistSorting =
                    codableSS.offlinePlaylistSorting
                sortingState.offlinePlaylistReversed =
                    codableSS.offlinePlaylistReversed
                sortingState.offlineAlbumSorting = codableSS.offlineAlbumSorting
                sortingState.offlineAlbumReversed =
                    codableSS.offlineAlbumReversed
                sortingState.offlineTrackSorting = codableSS.offlineTrackSorting
                sortingState.offlineTrackReversed =
                    codableSS.offlineTrackReversed
                sortingState.offlineVideoSorting =
                    codableSS.offlineVideoSorting ?? .dateAdded
                sortingState.offlineVideoReversed =
                    codableSS.offlineVideoReversed ?? false
                sortingState.favoritePlaylistShowsFolders =
                    codableSS.favoritePlaylistShowsFolders ?? true
            }
        }
    }

    private func restoreViewState() {
        if let data = StateStore.data(for: .viewStateStack) {
            if let tempStack = try? JSONDecoder().decode(
                [TidalSwiftView].self,
                from: data
            ),
                // Searches aren't restored, see `saveViewState`
                tempStack.first?.viewType != .search
            {
                viewState.stack = tempStack
            }
        }
        UserDefaults.standard.removeObject(forKey: "SearchTerm")

        viewState.newReleasesIncludeEps = UserDefaults.standard.bool(
            forKey: "NewReleasesIncludeEps"
        )

        if let data = StateStore.data(for: .viewStateHistory) {
            Task { @MainActor in
                if let tempHistory = try? JSONDecoder().decode(
                    [TidalSwiftView].self,
                    from: data
                ) {
                    viewState.history = tempHistory
                }
            }
        }
        let tempMaxHistoryItems = UserDefaults.standard.integer(
            forKey: "ViewStateHistoryMaxItems"
        )
        if tempMaxHistoryItems != 0 {
            viewState.maxHistoryItems = tempMaxHistoryItems
        } else {
            viewState.maxHistoryItems = 100
        }
    }

    private func savePlaybackState(async: Bool = true) {
        let codablePI = CodablePlaybackInfo(
            fraction: player.playbackInfo.fraction,
            volume: player.playbackInfo.volume,
            shuffle: player.playbackInfo.shuffle,
            repeatState: player.playbackInfo.repeatState,
            pauseAfter: player.playbackInfo.pauseAfter,
            nonShuffledQueue: player.queueInfo.nonShuffledQueue,
            queue: player.queueInfo.queue,
            currentIndex: player.queueInfo.currentIndex,
            history: player.queueInfo.history,
            maxHistoryItems: player.queueInfo.maxHistoryItems
        )
        UserDefaults.standard.set(
            player.nextAudioQuality.rawValue,
            forKey: "audioQuality"
        )
        UserDefaults.standard.set(
            player.preferDolbyAtmos,
            forKey: "preferDolbyAtmos"
        )
        if async {
            Task.detached(priority: .utility) {
                let playbackInfoData = try? JSONEncoder().encode(codablePI)
                StateStore.set(playbackInfoData, for: .playbackInfo)
            }
        } else {
            let playbackInfoData = try? JSONEncoder().encode(codablePI)
            StateStore.set(playbackInfoData, for: .playbackInfo)
        }
    }

    private func saveViewState(async: Bool = true) {
        UserDefaults.standard.set(
            viewState.newReleasesIncludeEps,
            forKey: "NewReleasesIncludeEps"
        )
        UserDefaults.standard.set(
            viewState.maxHistoryItems,
            forKey: "ViewStateHistoryMaxItems"
        )
        // A search isn't saved, so the app opens on the last collection page instead
        let stackSnapshot = viewState.stack.first?.viewType == .search ? nil : viewState.stack
        let historySnapshot = viewState.history
        if async {
            Task.detached(priority: .utility) {
                if let stackSnapshot {
                    let viewStackData = try? JSONEncoder().encode(stackSnapshot)
                    StateStore.set(viewStackData, for: .viewStateStack)
                }
                let viewHistoryData = try? JSONEncoder().encode(historySnapshot)
                StateStore.set(viewHistoryData, for: .viewStateHistory)
            }
        } else {
            if let stackSnapshot {
                let viewStackData = try? JSONEncoder().encode(stackSnapshot)
                StateStore.set(viewStackData, for: .viewStateStack)
            }
            let viewHistoryData = try? JSONEncoder().encode(historySnapshot)
            StateStore.set(viewHistoryData, for: .viewStateHistory)
        }
    }

    private func saveFavoritesSortingState() {
        let codableSS = CodableSortingState(
            favoritePlaylistSorting: sortingState.favoritePlaylistSorting,
            favoritePlaylistReversed: sortingState.favoritePlaylistReversed,
            favoriteAlbumSorting: sortingState.favoriteAlbumSorting,
            favoriteAlbumReversed: sortingState.favoriteAlbumReversed,
            favoriteTrackSorting: sortingState.favoriteTrackSorting,
            favoriteTrackReversed: sortingState.favoriteTrackReversed,
            favoriteVideoSorting: sortingState.favoriteVideoSorting,
            favoriteVideoReversed: sortingState.favoriteVideoReversed,
            favoriteArtistSorting: sortingState.favoriteArtistSorting,
            favoriteArtistReversed: sortingState.favoriteArtistReversed,
            offlinePlaylistSorting: sortingState.offlinePlaylistSorting,
            offlinePlaylistReversed: sortingState.offlinePlaylistReversed,
            offlineAlbumSorting: sortingState.offlineAlbumSorting,
            offlineAlbumReversed: sortingState.offlineAlbumReversed,
            offlineTrackSorting: sortingState.offlineTrackSorting,
            offlineTrackReversed: sortingState.offlineTrackReversed,
            offlineVideoSorting: sortingState.offlineVideoSorting,
            offlineVideoReversed: sortingState.offlineVideoReversed,
            favoritePlaylistShowsFolders: sortingState
                .favoritePlaylistShowsFolders
        )
        let codableSSData = try? JSONEncoder().encode(codableSS)
        UserDefaults.standard.set(codableSSData, forKey: "SortingState")
    }

    private func saveViewCache(async: Bool = true) {
        let cacheSnapshot = viewState.cache
        if async {
            Task.detached(priority: .utility) {
                let viewCacheData = try? JSONEncoder().encode(cacheSnapshot)
                StateStore.set(viewCacheData, for: .viewCache)
            }
        } else {
            let viewCacheData = try? JSONEncoder().encode(cacheSnapshot)
            StateStore.set(viewCacheData, for: .viewCache)
        }
    }

    func saveState() {
        for service in streaming.services {
            service.persistSession()
        }
        savePlaybackState(async: false)
        saveViewState(async: false)
        saveViewCache(async: false)
        saveFavoritesSortingState()
    }

    private func closeModals() {
        loginInfo.showModal = false
        playlistEditingValues.showAddTracksModal = false
        playlistEditingValues.showRemoveTracksModal = false
        playlistEditingValues.showDeleteModal = false
        playlistEditingValues.showEditModal = false
        playlistEditingValues.folderSheet = nil
    }

    private func startSaveLoop() {
        saveTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(10))
                } catch {
                    return
                }
                self?.saveUnsavedChanges()
            }
        }
    }

    private func saveUnsavedChanges() {
        if player.playbackInfo.hasUnsavedChanges
            || player.queueInfo.hasUnsavedChanges
        {
            player.playbackInfo.hasUnsavedChanges = false
            player.queueInfo.hasUnsavedChanges = false
            savePlaybackState()
        }
        if viewState.hasUnsavedChanges {
            viewState.hasUnsavedChanges = false
            saveViewState()
        }
        if sortingState.hasUnsavedChanges {
            sortingState.hasUnsavedChanges = false
            saveFavoritesSortingState()
        }
    }

    // MARK: Menu Actions

    func goToAlbum() {
        guard hasCurrentTrack else { return }
        let track = player.queueInfo.queue[player.queueInfo.currentIndex]
        viewState.navigate(to: [.album(id: track.album.id, album: track.album)])
    }

    func goToArtist() {
        guard hasCurrentTrack else { return }
        let track = player.queueInfo.queue[player.queueInfo.currentIndex]
        guard !track.artists.isEmpty else { return }
        viewState.navigate(to: [
            .artist(id: track.artists[0].id, artist: track.artists[0])
        ])
    }

    func addCurrentTrackToFavorites() {
        guard hasCurrentTrack else { return }
        favoritesState.add(
            track: player.queueInfo.queue[player.queueInfo.currentIndex]
        )
    }

    func removeCurrentTrackFromFavorites() {
        guard hasCurrentTrack else { return }
        favoritesState.remove(
            track: player.queueInfo.queue[player.queueInfo.currentIndex]
        )
    }

    func addCurrentTrackToPlaylist() {
        guard hasCurrentTrack else { return }
        let track = player.queueInfo.queue[player.queueInfo.currentIndex]
        playlistEditingValues.set(tracks: [track])
        playlistEditingValues.showAddTracksModal = true
    }

    func addCurrentAlbumToFavorites() {
        guard hasCurrentTrack else { return }
        favoritesState.add(
            album: player.queueInfo.queue[player.queueInfo.currentIndex].album,
            isPartial: true
        )
    }

    func removeCurrentAlbumFromFavorites() {
        guard hasCurrentTrack else { return }
        favoritesState.remove(
            album: player.queueInfo.queue[player.queueInfo.currentIndex].album
        )
    }

    func addQueueToPlaylist() {
        let tracks = player.queueInfo.queue
        playlistEditingValues.set(tracks: tracks)
        playlistEditingValues.showAddTracksModal = true
    }

    func togglePlay() {
        player.togglePlay()
    }

    /// Shows the player's state in the Play/Pause control and follows what the controls send
    private func connectWidgets() {
        let playbackInfo = player.playbackInfo
        logger.debug("Connecting widgets through \(WidgetBridge.appGroup ?? "no app group", privacy: .public)")
        playbackInfo.onPlayingChange = WidgetBridge.publish(isPlaying:)
        WidgetBridge.publish(isPlaying: playbackInfo.playing)
        // Picks up what changed in the widget with this version, like where tapping it goes
        WidgetBridge.reloadWidgets()
        WidgetBridge.observeControls { [weak self] command in
            self?.perform(command)
        }
    }

    private func perform(_ command: WidgetBridge.ControlCommand) {
        logger.debug("Control command: \(command.rawValue, privacy: .public)")
        switch command {
            case .play:
                if !player.playbackInfo.playing {
                    player.play()
                }
            case .pause:
                if player.playbackInfo.playing {
                    player.pause()
                }
            case .next:
                player.next()
            case .playAlbum:
                if let id = WidgetBridge.takePlayAlbumRequest() {
                    playAlbum(id: id)
                }
        }
    }

    /// Plays the album and opens it, as a double click on it does
    private func playAlbum(id: Int) {
        Task {
            guard let album = await session.album(albumId: id) else {
                logger.error("Couldn't load album \(id) to play")
                return
            }
            player.add(album: album, .now)
            viewState.navigate(
                to: [.album(id: album.id, album: album)],
                openFirstTrackAsNowPlaying: true
            )
        }
    }

    /// A `tondal://` link, as from the random album widget, or a Play/Pause control that launched the app
    func open(_ url: URL) {
        switch WidgetBridge.Link(url: url) {
            case .tidal(let link):
                viewState.open(link)
            case .playAlbum(let id):
                playAlbum(id: id)
            case .command(let command):
                perform(command)
            case nil:
                logger.error("Can't open \(url, privacy: .public)")
        }
    }

    func stop() {
        player.stop()
    }

    func next() {
        player.next()
    }

    func previous() {
        player.previous()
    }

    func increaseVolume() {
        player.increaseVolume()
    }

    func decreaseVolume() {
        player.decreaseVolume()
    }

    func toggleMute() {
        player.toggleMute()
    }

    func toggleShuffle() {
        player.playbackInfo.shuffle.toggle()
    }

    func setRepeatState(_ repeatState: RepeatState) {
        player.playbackInfo.repeatState = repeatState
    }

    func togglePauseAfterCurrentTrack() {
        player.playbackInfo.pauseAfter.toggle()
    }

    func setAudioQuality(_ audioQuality: AudioQuality) {
        player.setAudioQuality(to: audioQuality)
        player.playbackInfo.hasUnsavedChanges = true
    }

    func setOfflineAudioQuality(_ audioQuality: AudioQuality) {
        offline.setAudioQuality(to: audioQuality)
        offlineAudioQuality = offline.audioQuality
    }

    func toggleOfflinePreferDolbyAtmos() {
        offline.setPreferDolbyAtmos(to: !offline.preferDolbyAtmos)
        offlinePreferDolbyAtmos = offline.preferDolbyAtmos
    }

    func togglePreferDolbyAtmos() {
        player.setPreferDolbyAtmos(to: !player.preferDolbyAtmos)
        player.playbackInfo.hasUnsavedChanges = true
    }

    func clearQueue() {
        player.clearQueue(leavingCurrent: true)
    }

    func accountInfo() {
        #if canImport(AppKit)
            guard let userId = session.userId else { return }
            Task {
                guard let user = await session.user(userId: userId) else {
                    return
                }
                let controller = ResizableWindowControllerFactory.create(
                    rootView:
                        AccountInfoView(session: session)
                        .environment(viewState)
                        .environment(offline)
                )
                controller.window?.title = user.username
                controller.showWindow(nil)
            }
        #else
            logger.debug("Coming soon")
        #endif
    }

    func refreshAccessToken() {
        Task {
            do {
                try await session.refreshAccessToken()
            } catch {
                logger.error(
                    "Refresh Access Token failed. Error: \(String(describing: error))"
                )
            }
        }
    }

    func refreshSessionIfNeeded(populateVariables: Bool = false) async {
        guard !session.loginKinds.isEmpty else { return }
        do {
            try await session.refreshAccessTokenIfNeeded()
            if populateVariables {
                try await session.populateVariablesForAccessToken()
            }
            session.saveConfig()
            loginInfo.loginKinds = session.loginKinds
        } catch SessionError.network(let underlying) {
            // The stored credentials may still be valid — keep the session
            logger.error("Couldn't reach Tidal while refreshing session: \(underlying)")
        } catch SessionError.notLoggedIn, SessionError.invalidCredentials {
            loginInfo.loginKinds = session.loginKinds
            if session.loginKinds.isEmpty {
                loginInfo.showModal = true
            }
        } catch {
            logger.error("Session refresh failed: \(error)")
        }
    }

    private func startSessionRefreshLoop() {
        sessionRefreshTask?.cancel()
        sessionRefreshTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30 * 60))
                guard !Task.isCancelled else { return }
                await refreshSessionIfNeeded()
            }
        }
    }

    func logout() {
        offline.removeAll()
        closeModals()
        player.clearQueue()
        for service in streaming.services {
            service.logout()
        }
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
        // The library only removes its own data, so this clears the app's settings, caches and offline database
        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
        StateStore.removeAll()
        viewState.clearEverything()
        ArtworkCache.shared.clearCache()
        loginInfo.loginKinds = []
        loginInfo.addingKind = nil
        loginInfo.showModal = true
        favoritesState.clear()
    }

    /// Logs in with the other kind as well, for both Hi-Res and Dolby Atmos
    func addLogin(_ kind: LoginKind) {
        loginInfo.addingKind = kind
        loginInfo.showModal = true
    }

    #if canImport(AppKit)
        func chooseDownloadFolder() {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.prompt = "Move Downloads Here"
            panel.message = "Choose an empty folder or one that already holds Tondal downloads."
            panel.directoryURL = offline.folderURL.deletingLastPathComponent()
            guard panel.runModal() == .OK, let url = panel.url else { return }
            moveDownloads(to: url)
        }

        func showDownloadFolder() {
            NSWorkspace.shared.activateFileViewerSelecting([offline.folderURL])
        }
    #endif

    func moveDownloads(to url: URL) {
        Task {
            do throws(DownloadFolder.Problem) {
                try await offline.moveFolder(to: url)
            } catch {
                downloadFolderProblem = error
            }
        }
    }

    func removeAllOfflineContent() {
        Task {
            offline.removeAll()
            viewState.clearEverything()
            ArtworkCache.shared.clearCache()
        }
    }

    var checkUpdateURL: URL? {
        var components = URLComponents(string: "https://tondal.rcex.live")
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !version.isEmpty {
            components?.queryItems = [URLQueryItem(name: "checkVersion", value: version)]
        }
        return components?.url
    }
}

private struct TidalSwiftCommands: Commands {
    let appModel: TidalSwiftAppModel
    @Environment(\.openURL) private var openURL
    @FocusedValue(\.searchFieldFocus) private var searchFieldFocus

    /// Only the Hi-Res login gets Max and the Low qualities, so without it they stay visible, but disabled
    @ViewBuilder
    private var audioQualityOptions: some View {
        let hasHiResLogin = appModel.loginInfo.loginKinds.contains(.pkce)
        Text("Low (96 kbps)").tag(AudioQuality.low)
            .disabled(!hasHiResLogin)
        Text("Low (320 kbps)").tag(AudioQuality.medium)
            .disabled(!hasHiResLogin)
        Text("High (Lossless)").tag(AudioQuality.high)
        Text("Max (Hi-Res Lossless)").tag(AudioQuality.max)
            .disabled(!hasHiResLogin)
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Divider()
            Button("Check for Update Online…") {
                if let url = appModel.checkUpdateURL {
                    openURL(url)
                }
            }
        }

        #if canImport(AppKit)
            CommandGroup(replacing: .appTermination) {
                Button("Quit TidalSwift") {
                    appModel.quit()
                }
                .keyboardShortcut("q", modifiers: .command)
            }
        #endif

        CommandMenu("Track") {
            Button("Go to Album", systemImage: "square.stack") {
                appModel.goToAlbum()
            }
            .labelStyle(.titleAndIcon)
            .disabled(!appModel.hasCurrentTrack)

            Button("Go to Artist", systemImage: "music.mic") {
                appModel.goToArtist()
            }
            .labelStyle(.titleAndIcon)
            .disabled(!appModel.hasCurrentTrack)

            if !appModel.trackIsFavorite {
                Button("Add to Library") {
                    appModel.addCurrentTrackToFavorites()
                }
                .disabled(!appModel.hasCurrentTrack)
            }

            Button("Add to Playlist") {
                appModel.addCurrentTrackToPlaylist()
            }
            .disabled(!appModel.hasCurrentTrack)

            if !appModel.albumIsFavorite {
                Button("Add Album to Library") {
                    appModel.addCurrentAlbumToFavorites()
                }
                .disabled(!appModel.hasCurrentTrack)
            }

            Button("Add Queue to Playlist") {
                appModel.addQueueToPlaylist()
            }
            .disabled(appModel.player.queueInfo.queue.isEmpty)

            // Removing comes last, in a section of its own
            if appModel.trackIsFavorite || appModel.albumIsFavorite {
                Divider()
                // The menu bar can't colour them, but they ask first like the context menus
                if appModel.trackIsFavorite {
                    Button("Remove from Library", role: .destructive) {
                        let title = appModel.player.queueInfo.currentItem?.title ?? ""
                        appModel.playlistEditingValues.removal = RemovalConfirmation(
                            title: "Remove “\(title)” from Your Library?",
                            actionTitle: "Remove from Library",
                            action: appModel.removeCurrentTrackFromFavorites
                        )
                    }
                    .disabled(!appModel.hasCurrentTrack)
                }
                if appModel.albumIsFavorite {
                    Button("Remove Album from Library", role: .destructive) {
                        let title = appModel.player.queueInfo.currentItem?.album.title ?? ""
                        appModel.playlistEditingValues.removal = RemovalConfirmation(
                            title: "Remove “\(title)” from Your Library?",
                            actionTitle: "Remove Album from Library",
                            action: appModel.removeCurrentAlbumFromFavorites
                        )
                    }
                    .disabled(!appModel.hasCurrentTrack)
                }
            }
        }

        CommandMenu("Control") {
            Button(appModel.player.playbackInfo.playing ? "Pause" : "Play") {
                appModel.togglePlay()
            }
            .keyboardShortcut(.space, modifiers: [])  // Explicit empty modifiers required because of implicit CMD modifier
            .disabled(!appModel.hasCurrentTrack)
            Button("Stop") {
                appModel.stop()
            }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(!appModel.hasCurrentTrack)
            Button("Next") {
                appModel.next()
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(!appModel.hasCurrentTrack)
            Button("Previous") {
                appModel.previous()
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .disabled(!appModel.hasCurrentTrack)

            Divider()

            Button("Increase Volume") {
                appModel.increaseVolume()
            }
            .keyboardShortcut(.upArrow, modifiers: .command)
            Button("Decrease Volume") {
                appModel.decreaseVolume()
            }
            .keyboardShortcut(.downArrow, modifiers: .command)
            Toggle(
                "Mute",
                isOn: Binding(
                    get: { appModel.player.playbackInfo.volume == 0 },
                    set: { _ in appModel.toggleMute() }
                )
            )

            Divider()

            Toggle(
                "Shuffle",
                isOn: Binding(
                    get: { appModel.player.playbackInfo.shuffle },
                    set: { _ in appModel.toggleShuffle() }
                )
            )

            Picker(
                "Repeat",
                selection: Binding(
                    get: { appModel.player.playbackInfo.repeatState },
                    set: { appModel.setRepeatState($0) }
                )
            ) {
                Text("Off").tag(RepeatState.off)
                Text("All").tag(RepeatState.all)
                Text("Single").tag(RepeatState.single)
            }

            Toggle(
                "Pause After Current Track",
                isOn: Binding(
                    get: { appModel.player.playbackInfo.pauseAfter },
                    set: { _ in appModel.togglePauseAfterCurrentTrack() }
                )
            )

            Divider()

            Menu("Audio Quality") {
                Picker(
                    "Audio Quality",
                    selection: Binding(
                        get: { appModel.player.nextAudioQuality },
                        set: { appModel.setAudioQuality($0) }
                    )
                ) {
                    audioQualityOptions
                }
                .pickerStyle(.inline)
                .labelsHidden()

                Divider()

                Toggle(
                    "Prefer Dolby Atmos",
                    isOn: Binding(
                        get: { appModel.player.preferDolbyAtmos },
                        set: { _ in appModel.togglePreferDolbyAtmos() }
                    )
                )
            }

            Menu("Downloads") {
                Picker(
                    "Download Audio Quality",
                    selection: Binding(
                        get: { appModel.offlineAudioQuality },
                        set: { appModel.setOfflineAudioQuality($0) }
                    )
                ) {
                    audioQualityOptions
                }
                .pickerStyle(.inline)
                .labelsHidden()

                Divider()

                Toggle(
                    "Prefer Dolby Atmos",
                    isOn: Binding(
                        get: { appModel.offlinePreferDolbyAtmos },
                        set: { _ in appModel.toggleOfflinePreferDolbyAtmos() }
                    )
                )
            }

            Divider()

            Button("Clear Queue") {
                appModel.clearQueue()
            }
            .disabled(appModel.player.queueInfo.queue.isEmpty)
        }

        #if canImport(AppKit)
            CommandGroup(after: .newItem) {
                Divider()

                Button("Show Downloads Folder in Finder") {
                    appModel.showDownloadFolder()
                }
                Button("Change Downloads Folder…") {
                    appModel.chooseDownloadFolder()
                }
                .disabled(appModel.offline.isMovingFolder)
                Button("Move Downloads Back to ~/Music/Tidal") {
                    appModel.moveDownloads(to: DownloadFolder.defaultFolder.url)
                }
                .disabled(appModel.offline.isDefaultFolder || appModel.offline.isMovingFolder)
            }
        #endif

        CommandMenu("Account") {
            Button("Account Info") {
                appModel.accountInfo()
            }
            Button("Refresh Access Token") {
                appModel.refreshAccessToken()
            }
            // Only one login exists, so the other one can be added
            if appModel.loginInfo.loginKinds.count == 1,
                let kind = appModel.loginInfo.loginKinds.first
            {
                Button("Add \(kind.other.name) Login…") {
                    appModel.addLogin(kind.other)
                }
            }

            // Removing comes last, in a section of its own
            Divider()

            Button("Remove All Downloads…", role: .destructive) {
                appModel.confirmsOfflineRemoval = true
            }
            Button("Logout…", role: .destructive) {
                appModel.confirmsLogout = true
            }
        }

        CommandGroup(after: .textEditing) {
            Button("Find") {
                searchFieldFocus?.wrappedValue = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(searchFieldFocus == nil)
        }
    }
}
