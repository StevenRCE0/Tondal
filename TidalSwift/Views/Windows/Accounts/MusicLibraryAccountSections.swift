#if os(macOS)
import AppKit
import SwiftUI

struct MusicLibraryAccountSections: View {
    let model: ServiceAccountModel<MusicLibraryStreamingService>

    @State private var snapshot: MusicLibrarySnapshot?
    @State private var errorMessage: String?
    @State private var folderProblem: MusicLibraryMediaFolder.Problem?
    @State private var isChangingFolder = false

    private var mediaFolder: URL? {
        model.service.mediaFolder.url ?? snapshot?.mediaFolder
    }

    var body: some View {
        if model.isLoggedIn {
            MusicLibraryAccountSectionsContent(
                summary: snapshot.map(MusicLibrarySummary.init),
                errorMessage: errorMessage,
                mediaFolder: mediaFolder,
                isDefaultFolder: model.service.mediaFolder.url == nil,
                isChangingFolder: isChangingFolder,
                folderProblem: $folderProblem,
                onShowFolder: showFolder,
                onChangeFolder: chooseFolder,
                onResetFolder: model.service.mediaFolder.reset
            )
            .task {
                await load()
            }
        } else {
            ServiceAccountSections(model: model)
        }
    }

    private func load() async {
        do {
            snapshot = try await model.service.currentSnapshot()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func showFolder() {
        guard let mediaFolder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([mediaFolder])
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use This Folder"
        panel.message = "Choose the folder the Music app keeps its songs in."
        panel.directoryURL = mediaFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isChangingFolder = true
        Task {
            do {
                try await model.service.setMediaFolder(to: url)
            } catch let problem as MusicLibraryMediaFolder.Problem {
                folderProblem = problem
            } catch {
                folderProblem = .notAccessible(error)
            }
            isChangingFolder = false
        }
    }
}

struct MusicLibrarySummary {
    var songs: Int
    var albums: Int
    var artists: Int
    var playlists: Int

    init(songs: Int, albums: Int, artists: Int, playlists: Int) {
        self.songs = songs
        self.albums = albums
        self.artists = artists
        self.playlists = playlists
    }

    init(_ snapshot: MusicLibrarySnapshot) {
        self.init(
            songs: snapshot.tracks.count,
            albums: snapshot.albums.count,
            artists: snapshot.artists.count,
            playlists: snapshot.playlists.count
        )
    }
}

struct MusicLibraryAccountSectionsContent: View {
    let summary: MusicLibrarySummary?
    var errorMessage: String?
    var mediaFolder: URL?
    var isDefaultFolder = true
    var isChangingFolder = false
    @Binding var folderProblem: MusicLibraryMediaFolder.Problem?
    var onShowFolder: () -> Void = {}
    var onChangeFolder: () -> Void = {}
    var onResetFolder: () -> Void = {}

    var body: some View {
        Section {
            if let summary {
                LabeledContent("Songs", value: summary.songs.formatted())
                LabeledContent("Albums", value: summary.albums.formatted())
                LabeledContent("Artists", value: summary.artists.formatted())
                LabeledContent("Playlists", value: summary.playlists.formatted())
                AccountFolderRow(
                    title: "Media Folder",
                    folder: mediaFolder,
                    isDefaultFolder: isDefaultFolder,
                    isBusy: isChangingFolder,
                    resetTitle: "Use Default Folder",
                    moreLabel: "More media folder settings",
                    onShow: onShowFolder,
                    onChange: onChangeFolder,
                    onReset: onResetFolder
                )
                .alert(
                    isPresented: Binding(
                        get: { folderProblem != nil },
                        set: { if !$0 { folderProblem = nil } }
                    ),
                    error: folderProblem
                ) { _ in
                    Button("OK", role: .cancel) {}
                } message: { problem in
                    Text(problem.recoverySuggestion ?? "")
                }
            } else if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        } header: {
            Text("Library")
        } footer: {
            Text("Only songs stored as files on this Mac show here. Songs only in iCloud and Apple Music downloads, which are copy-protected, are left out. Changes made in the Music app show up within a minute. If your songs are outside your Music folder, for example on an external drive, choose their folder so Tondal can play them.")
        }
    }
}

#Preview {
    Form {
        MusicLibraryAccountSectionsContent(
            summary: MusicLibrarySummary(
                songs: 3_907,
                albums: 341,
                artists: 512,
                playlists: 18
            ),
            mediaFolder: URL(filePath: "/Users/alex/Music/Music/Media.localized"),
            folderProblem: .constant(nil)
        )
    }
    .formStyle(.grouped)
    .frame(width: 560, height: 360)
}
#endif
