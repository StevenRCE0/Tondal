#if os(macOS)
import SwiftUI

struct MusicLibraryAccountSections: View {
    let model: ServiceAccountModel<MusicLibraryStreamingService>

    @State private var snapshot: MusicLibrarySnapshot?
    @State private var errorMessage: String?

    var body: some View {
        if model.isLoggedIn {
            MusicLibraryAccountSectionsContent(
                summary: snapshot.map(MusicLibrarySummary.init),
                errorMessage: errorMessage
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
}

struct MusicLibrarySummary {
    var songs: Int
    var albums: Int
    var artists: Int
    var playlists: Int
    var mediaFolder: URL?

    init(songs: Int, albums: Int, artists: Int, playlists: Int, mediaFolder: URL?) {
        self.songs = songs
        self.albums = albums
        self.artists = artists
        self.playlists = playlists
        self.mediaFolder = mediaFolder
    }

    init(_ snapshot: MusicLibrarySnapshot) {
        self.init(
            songs: snapshot.tracks.count,
            albums: snapshot.albums.count,
            artists: snapshot.artists.count,
            playlists: snapshot.playlists.count,
            mediaFolder: snapshot.mediaFolder
        )
    }
}

struct MusicLibraryAccountSectionsContent: View {
    let summary: MusicLibrarySummary?
    var errorMessage: String?

    var body: some View {
        Section {
            if let summary {
                LabeledContent("Songs", value: summary.songs.formatted())
                LabeledContent("Albums", value: summary.albums.formatted())
                LabeledContent("Artists", value: summary.artists.formatted())
                LabeledContent("Playlists", value: summary.playlists.formatted())
                LabeledContent("Media Folder", value: summary.mediaFolder?.path(percentEncoded: false) ?? "–")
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
            Text("Only songs stored as files on this Mac show here. Songs only in iCloud and Apple Music downloads, which are copy-protected, are left out. Changes made in the Music app show up within a minute.")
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
                playlists: 18,
                mediaFolder: URL(filePath: "/Users/alex/Music/Music/Media.localized")
            )
        )
    }
    .formStyle(.grouped)
    .frame(width: 560, height: 360)
}
#endif
