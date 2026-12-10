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
    @Environment(\.collectionSelection) private var selection
    @AppStorage("GridItemSize") private var gridItemSize: Double = 170
    /// Set inside a grid, which grows its items to fill the width
    @Environment(\.gridItemSize) private var gridFillSize

    private var itemSize: CGFloat {
        gridFillSize ?? CGFloat(gridItemSize)
    }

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

    /// Selected in its collection, or outside one open in the next column
    private var isHighlighted: Bool {
        selection.map { $0.contains(album.collectionKey) } ?? isInHierarchy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                if let albumUrl = album.getCoverUrl(
                    session: session,
                    resolution: 640
                ) {
                    AsyncImage(url: albumUrl, maxPixelSize: 360)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: itemSize, height: itemSize)
                        .cornerRadius(CORNERRADIUS)
                        .accessibilityHidden(true)
                } else {
                    ZStack {
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: itemSize, height: itemSize)
                            .cornerRadius(CORNERRADIUS)
                        if album.streamReady ?? false {
                            Text(album.title)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.center)
                                .lineLimit(5)
                                .padding(8)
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
            VStack(alignment: .leading, spacing: 2) {
                titleTextWithBadges(
                    album.title,
                    badges: album.badgeSymbols(isOffline: isOffline)
                )
                .font(.system(size: 13))
                .lineLimit(2)
                if showArtists {
                    if let artists = album.artists {  // Multiple Artists
                        Text(artists.formArtistString())
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    } else if let artist = album.artist {  // Single Artist
                        Text(artist.name)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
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
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    isHighlighted
                        ? Color.accentColor.opacity(0.12) : Color.clear
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    isHighlighted
                        ? Color.accentColor.opacity(0.45) : Color.clear,
                    lineWidth: 1.5
                )
        )
        .help(toolTipString)
        .id(album.collectionKey)
        .onTapGesture(count: 2, perform: play)
        .onTapGesture(count: 1, perform: click)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) {
            open()
        }
        .accessibilityAction(named: "Play", play)
        .contextMenu {
            AlbumContextMenu(album: album, session: session, player: player)
        }
    }

    /// Selects it in its collection and opens it: in place with Shift, which selects a range, or Option,
    /// and not at all with Command, which adds it to the selection or removes it
    private func click() {
        guard album.streamReady ?? false else { return }
        switch selection?.click(album.collectionKey)
            ?? .open(scrollsToTarget: true)
        {
        case .open(let scrollsToTarget):
            open(scrollsToTarget: scrollsToTarget)
        case .select:
            break
        }
    }

    /// - Parameter scrollsToTarget: Without, the columns stay where they are
    private func open(scrollsToTarget: Bool = true) {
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
