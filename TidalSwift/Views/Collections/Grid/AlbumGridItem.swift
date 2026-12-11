//
//  AlbumGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "AlbumGridItem")

struct AlbumGridItem: View {
    let album: Album
    let showArtists: Bool
    let showReleaseDate: Bool
    let session: Session
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(Offline.self) private var offline
    @Environment(\.columnID) private var columnID
    @GridItemWidth private var itemSize

    private var isOffline: Bool {
        offline.isAlbumOffline(album: album)
    }

    init(
        album: Album,
        showArtists: Bool,
        showReleaseDate: Bool = false,
        session: Session,
        player: Player
    ) {
        self.album = album
        self.showArtists = showArtists
        self.showReleaseDate = showReleaseDate
        self.session = session
        self.player = player
    }

    private var isInHierarchy: Bool {
        viewState.stack.contains { $0.viewType == .album && $0.album == album }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tile.captionSpacing) {
            ZStack(alignment: .bottomTrailing) {
                if let albumUrl = album.getCoverUrl(
                    session: session,
                    resolution: 640
                ) {
                    AsyncImage(url: albumUrl, maxPixelSize: 360)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: itemSize, height: itemSize)
                        .cornerRadius(Artwork.cornerRadius)
                        .accessibilityHidden(true)
                } else {
                    ZStack {
                        Rectangle()
                            .fill(Artwork.placeholder)
                            .frame(width: itemSize, height: itemSize)
                            .cornerRadius(Artwork.cornerRadius)
                        if album.streamReady ?? false {
                            Text(album.title)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.center)
                                .lineLimit(5)
                                .padding(Tile.textInset)
                                .frame(width: itemSize)
                        } else {
                            Text("Album not available")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(width: itemSize)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Metadata.lineSpacing) {
                titleTextWithBadges(
                    album.title,
                    badges: Badges(for: album, isOffline: isOffline)
                )
                .font(.system(size: 13))
                .lineLimit(2)
                if showArtists {
                    let artists =
                        album.artists ?? (album.artist.map { [$0] } ?? [])
                    if !artists.isEmpty {
                        HeaderArtistsLink(artists: artists, placement: .gridItem)
                            .font(.system(size: 12))
                    } else {
                        Text("Unknown Artist")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                }
                if showReleaseDate, let releaseDate = album.releaseDate {
                    Text(DateFormatter.dateOnly.string(from: releaseDate))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(width: itemSize, alignment: .leading)
        }
        .selectableGridItem(key: album.collectionKey, isOpen: isInHierarchy, isEnabled: album.streamReady ?? false, open: open, play: play)
        .help(toolTipString)
        .contextMenu {
            AlbumContextMenu(album: album, session: session, player: player)
        }
    }

    private func open(scrollsToTarget: Bool) {
        logger.debug("First Click. \(album.title)")
        if album.streamReady ?? false {
            viewState.navigate(
                to: [.album(id: album.id, album: album)],
                from: columnID,
                scrollsToTarget: scrollsToTarget
            )
        }
    }

    private func play() {
        logger.debug("Second Click. \(album.title)")
        player.add(album: album, .now)
        viewState.navigate(
            to: [.album(id: album.id, album: album)],
            openFirstTrackAsNowPlaying: true,
            from: columnID
        )
    }

    private var toolTipString: String {
        var s = album.title
        if let artists = album.artists {
            s += " – \(artists.formArtistString())"
        }
        return s
    }
}
