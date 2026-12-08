//
//  AlbumView.swift
//  SwiftUI Player
//
//  Created by Melvin Gundlach on 02.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "AlbumView")

struct AlbumView: View {
    let session: Session
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(Offline.self) private var offline
    @Environment(FavoritesState.self) private var favoritesState
    @Environment(\.columnIndex) private var columnIndex

    @State private var cloudPressed: Bool = false
    @State private var isOffline: Bool = false
    @State private var contentWidth: CGFloat = 1200
    /// Groups the movements of classical works under their work's title
    @AppStorage("ClassicalInfo") private var showsClassicalInfo = true

    var body: some View {
        VStack(spacing: 0) {
            let currentView = viewState.view(at: columnIndex)
            if let album = currentView?.album {
                let tracks = currentView?.tracks
                ColumnHeaderBar(title: album.title) {
                    let artists =
                        album.artists ?? (album.artist.map { [$0] } ?? [])
                    if !artists.isEmpty {
                        HStack(spacing: 4) {
                            Text("By")
                                .foregroundStyle(.secondary)
                            HeaderArtistsLink(artists: artists)
                        }
                        .font(.system(size: 12))
                        .lineLimit(1)
                    }
                } trailingContent: {
                    if let tracks, !tracks.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                playButton(tracks: tracks)
                                favoriteButton(for: album)
                                offlineButton(for: album)
                                shareButton(for: album)
                            }
                            .fixedSize(horizontal: true, vertical: false)

                            HStack(spacing: 12) {
                                playButton(tracks: tracks)
                                HeaderMoreMenu {
                                    favoriteButton(for: album)
                                    offlineButton(for: album)
                                    shareButton(for: album)
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)

                            HeaderMoreMenu {
                                playButton(tracks: tracks)
                                favoriteButton(for: album)
                                offlineButton(for: album)
                                shareButton(for: album)
                            }
                        }
                    }
                }
            } else {
                ColumnHeaderBar(title: "Album")
            }

            if let album = currentView?.album,
                let tracks = currentView?.tracks,
                !tracks.isEmpty
            {
                let infoWidth = max(240, contentWidth * (0.2 / 0.8))
                HStack(alignment: .top, spacing: 28) {
                    ScrollView {
                        leftColumn(album: album, tracks: tracks)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .columnContentPadding(horizontal: false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    ScrollView {
                        rightColumn(
                            album: album,
                            tracks: tracks,
                            infoWidth: infoWidth
                        )
                        .frame(width: infoWidth, alignment: .top)
                        .columnContentPadding(horizontal: false)
                    }
                    .frame(width: infoWidth)
                    .frame(maxHeight: .infinity)
                }
                .padding(.horizontal, ColumnLayout.contentInset)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { newWidth in
                    if abs(contentWidth - newWidth) > 1 {
                        contentWidth = newWidth
                    }
                }
            } else if currentView?.loadingState == .loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 10) {
                    Text("Album Unavailable")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    if viewState.stack.count > 1 {
                        Button("Dismiss") {
                            if let columnIndex {
                                viewState.removeColumn(at: columnIndex)
                            } else {
                                viewState.pop()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: viewState.view(at: columnIndex)?.album?.id) {
            guard let album = viewState.view(at: columnIndex)?.album else {
                return
            }
            isOffline = offline.isAlbumOffline(album: album)
        }
    }

    @ViewBuilder
    private func leftColumn(album: Album, tracks: [Track]) -> some View {
        TrackList(
            tracks: tracks,
            showCover: false,
            showAlbumTrackNumber: true,
            showArtist: false,
            showAlbum: false,
            playlist: nil,
            session: session,
            player: player,
            groupsWorks: showsClassicalInfo
        )
    }

    @ViewBuilder
    private func rightColumn(album: Album, tracks: [Track], infoWidth: CGFloat)
        -> some View
    {
        VStack(alignment: .leading, spacing: 16) {
            coverArtwork(for: album, width: infoWidth)

            albumMetadataGrid(album: album, tracks: tracks)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Credits")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                CreditsView(session: session, album: album, embedded: true)
                    .font(.system(size: 12))
            }
        }
    }

    @ViewBuilder
    private func coverArtwork(for album: Album, width: CGFloat) -> some View {
        if let coverUrl = album.getCoverUrl(session: session, resolution: 1280)
        {
            let cover = AsyncImage(url: coverUrl, maxPixelSize: 640)
                .aspectRatio(1, contentMode: .fit)
                .frame(width: width, height: width)
                .cornerRadius(CORNERRADIUS)
            #if canImport(AppKit)
                Button {
                    let controller = ImageWindowController(
                        imageUrl: coverUrl,
                        title: album.title
                    )
                    controller.window?.title = album.title
                    controller.showWindow(nil)
                } label: {
                    cover
                        .accessibilityLabel("Show cover in new window")
                        .help("Show cover in new window")
                }
                .buttonStyle(.plain)
            #else
                cover
                    .accessibilityHidden(true)
            #endif
        } else {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 240, height: 240)
                .cornerRadius(CORNERRADIUS)
        }
    }

    @ViewBuilder
    private func albumMetadataGrid(album: Album, tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                if let releaseDate = album.releaseDate {
                    metadataItem(
                        label: "Release Date",
                        value: DateFormatter.dateOnly.string(from: releaseDate)
                    )
                }
                Spacer()
                metadataItem(
                    label: "Format",
                    value: formatLabel(for: album),
                    alignment: .trailing
                )
            }
            HStack(alignment: .top) {
                if let numberOfTracks = album.numberOfTracks {
                    metadataItem(label: "Tracks", value: "\(numberOfTracks)")
                }
                Spacer()
                if let duration = album.duration {
                    metadataItem(
                        label: "Total Time",
                        value: secondsToHoursMinutesSecondsString(
                            seconds: duration
                        ),
                        alignment: .trailing
                    )
                }
            }
            if tracks.groupedByWork().contains(where: { $0.work != nil }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Classical Info")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Toggle(isOn: $showsClassicalInfo) {
                        Label(
                            showsClassicalInfo
                            ? "Parsed" : "Raw",
                            systemImage: showsClassicalInfo
                                ? "bookmark.square.fill" : "bookmark.square"
                        )
                        .font(.system(size: 12))
                        .labelStyle(.headerButton)
                        .underline(color: .secondary)
                    }
                    .toggleStyle(.button)
                    .buttonStyle(.plain)
                    .help("Group movements under the title of their work")
                }
            }
        }
        .padding(.top, 2)
    }

    private func metadataItem(
        label: String,
        value: String,
        alignment: HorizontalAlignment = .leading
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12))
        }
    }

    private func formatLabel(for album: Album) -> String {
        if album.hasHiRes {
            return "Hi-Res Lossless"
        } else if album.audioModes?.contains(.dolbyAtmos) ?? false {
            return "Dolby Atmos"
        } else if album.audioModes?.contains(.sony360RealityAudio) ?? false {
            return "360 Reality Audio"
        } else {
            return "Lossless"
        }
    }

    private func playButton(tracks: [Track]) -> some View {
        HeaderPlayButton {
            player.add(tracks: tracks, .now, playAt: 0)
            if let firstTrack = tracks.first {
                viewState.navigate(to: [.track(firstTrack, isNowPlaying: true)])
            }
        }
    }

    private func favoriteButton(for album: Album) -> some View {
        HeaderFavoriteButton(isFavorite: favoritesState.contains(album: album))
        {
            if favoritesState.contains(album: album) {
                logger.debug("Remove from Favorites")
                favoritesState.remove(album: album)
            } else {
                logger.debug("Add to Favorites")
                favoritesState.add(album: album)
            }
        }
    }

    @ViewBuilder
    private func shareButton(for album: Album) -> some View {
        if let url = album.url {
            ShareLink(
                item: url.tidalShareUrl,
                preview: SharePreview(album.title)
            ) {
                Text("Share")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func offlineButton(for album: Album) -> some View {
        if cloudPressed && !isOffline {
            Text("Downloading…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        } else {
            Button {
                if isOffline {
                    Task {
                        logger.debug("Remove from Offline")
                        await offline.remove(album: album)
                        cloudPressed = false
                        isOffline = false
                        viewState.refreshCurrentView()
                    }
                } else {
                    Task {
                        logger.debug("Add to Offline")
                        cloudPressed = true
                        await offline.add(album: album)
                        isOffline = true
                        viewState.refreshCurrentView()
                    }
                }
            } label: {
                Text(isOffline ? "Downloaded" : "Download")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Available Offline")
                    .accessibilityAddTraits(isOffline ? .isSelected : [])
            }
            .buttonStyle(.plain)
        }
    }
}
