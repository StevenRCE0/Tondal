//
//  TrackList.swift
//  SwiftUI Player
//
//  Created by Melvin Gundlach on 02.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "TrackList")

/// Tracks, or the tracks and videos of a playlist. Videos open in a window of their own and aren't added to the queue.
struct TrackList: View {
    let items: [PlaylistItem]
    /// The tracks of the items, which are played
    private let tracks: [Track]
    let showCover: Bool
    let showAlbumTrackNumber: Bool
    /// Without covers, whether a number stands in front of each track
    let showsTrackNumbers: Bool
    let showArtist: Bool
    let showAlbum: Bool
    let playlist: Playlist?  // Has to be nil if not displaying User Playlist
    let session: Session
    let player: Player
    /// Works of two or more movements, by the index of their first movement
    private let worksByStart: [Int: WorkGroup]
    /// Shown in place of the full title for tracks that are part of a work
    private let movementTitles: [Int: String]
    /// Only worth showing when the works are by more than one composer
    private let showsComposers: Bool

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(Offline.self) private var offline
    @Environment(FavoritesState.self) private var favoritesState
    @Environment(\.columnID) private var columnID
    @State private var listWidth: CGFloat = 700
    @State private var selection = CollectionSelection()

    /// - Parameter groupsWorks: Groups the movements of classical works under a header with the work's title
    init(
        tracks: [Track],
        showCover: Bool,
        showAlbumTrackNumber: Bool,
        showArtist: Bool,
        showAlbum: Bool,
        playlist: Playlist?,
        session: Session,
        player: Player,
        groupsWorks: Bool = false,
        showsTrackNumbers: Bool = true
    ) {
        self.init(
            items: tracks.map(PlaylistItem.track),
            showCover: showCover,
            showAlbumTrackNumber: showAlbumTrackNumber,
            showsTrackNumbers: showsTrackNumbers,
            showArtist: showArtist,
            showAlbum: showAlbum,
            playlist: playlist,
            session: session,
            player: player,
            groupsWorks: groupsWorks
        )
    }

    init(
        items: [PlaylistItem],
        showCover: Bool,
        showAlbumTrackNumber: Bool,
        showsTrackNumbers: Bool = true,
        showArtist: Bool,
        showAlbum: Bool,
        playlist: Playlist?,
        session: Session,
        player: Player,
        groupsWorks: Bool = false
    ) {
        self.items = items
        self.tracks = items.compactMap(\.track)
        self.showCover = showCover
        self.showAlbumTrackNumber = showAlbumTrackNumber
        self.showsTrackNumbers = showsTrackNumbers
        self.showArtist = showArtist
        self.showAlbum = showAlbum
        self.playlist = playlist
        self.session = session
        self.player = player

        // Item and track indices only line up without videos
        var worksByStart: [Int: WorkGroup] = [:]
        var movementTitles: [Int: String] = [:]
        if groupsWorks && tracks.count == items.count {
            for group in tracks.groupedByWork() where group.work != nil {
                worksByStart[group.range.lowerBound] = group
                for (index, movement) in zip(group.range, group.movements) {
                    movementTitles[index] = movement
                }
            }
        }
        self.worksByStart = worksByStart
        self.movementTitles = movementTitles
        self.showsComposers =
            Set(worksByStart.values.compactMap(\.composer)).count > 1
    }

    var body: some View {
        let inspectedTrackIds = Set(
            viewState.stack.compactMap {
                $0.viewType == .track ? $0.track?.id : nil
            }
        )
        let currentTrackId: Int? =
            !queueInfo.queue.isEmpty
            ? queueInfo.queue[queueInfo.currentIndex].id : nil
        // Videos open in a window of their own, so the arrow keys pass over them
        let keys = items.indices.map { index in
            items[index].track.map { Self.key(for: $0, at: index) }
        }
        let navigation = CollectionNavigation(
            keys: keys,
            values: items.map(\.track),
            openKey: items.indices.first { index in
                items[index].track.map { inspectedTrackIds.contains($0.id) }
                    ?? false
            }.flatMap { keys[$0] },
            open: { index in
                guard let track = items[index].track else { return }
                viewState.navigate(
                    to: [.track(track, isNowPlaying: false)],
                    from: columnID,
                    scrollsToTarget: false
                )
            }
        )
        LazyVStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                Group {
                    switch item {
                    case .track(let track):
                        let key = Self.key(for: track, at: index)
                        if let group = worksByStart[index],
                            let work = group.work
                        {
                            workHeader(work: work, group: group)
                        }
                        TrackRow(
                            track: track,
                            showCover: showCover,
                            showsTrackNumber: showsTrackNumbers,
                            showArtist: showArtist,
                            showAlbum: showAlbum,
                            trackNumber: showAlbumTrackNumber ? nil : index,
                            rowWidth: listWidth,
                            isCurrentTrack: currentTrackId == track.id,
                            isOffline: offline.isTrackOffline(track: track),
                            isFavorite: favoritesState.contains(track: track),
                            movementTitle: movementTitles[index],
                            session: session
                        )
                        .padding()
                        .padding(
                            .leading,
                            movementTitles[index] != nil ? 12 : 0
                        )
                        .background {
                            if selection.contains(key) {
                                Rectangle()
                                    .fill(Color.accentColor.opacity(0.12))
                            }
                        }
                        .contentShape(.rect)
                        .id(key)
                        .onTapGesture(count: 2) {
                            play(track, at: index)
                            viewState.navigate(
                                to: [.track(track, isNowPlaying: true)],
                                from: columnID
                            )
                        }
                        .onTapGesture(count: 1) {
                            // Opens in place with Shift, which selects a range, or Option, and not at all with Command,
                            // which adds it to the selection or removes it
                            if case .open(let scrollsToTarget) =
                                selection.click(key)
                            {
                                viewState.navigate(
                                    to: [.track(track, isNowPlaying: false)],
                                    from: columnID,
                                    scrollsToTarget: scrollsToTarget
                                )
                            }
                        }
                        .accessibilityAction {
                            play(track, at: index)
                        }
                        .contextMenu {
                            TrackContextMenu(
                                track: track,
                                indexInPlaylist: playlist != nil ? index : nil,
                                playlist: playlist,
                                collectionKey: key,
                                session: session,
                                player: player
                            )
                        }
                    case .video(let video):
                        VideoRow(
                            video: video,
                            showArtist: showArtist,
                            showAlbum: showAlbum,
                            rowWidth: listWidth,
                            session: session
                        )
                        .padding(.vertical, 5)
                        .contentShape(.rect)
                        .onTapGesture(count: 2) {
                            play(video)
                        }
                        .accessibilityAction {
                            play(video)
                        }
                        .contextMenu {
                            VideoContextMenu(
                                video: video,
                                indexInPlaylist: playlist != nil ? index : nil,
                                playlist: playlist,
                                session: session,
                                player: player
                            )
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    Divider()
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(listWidth - newWidth) > 1 {
                listWidth = newWidth
            }
        }
        .collectionNavigation(navigation, selection: selection, layout: .list)
    }

    /// A track's row in the collection, by its position, as a playlist can have a track twice
    private static func key(for track: Track, at index: Int) -> String {
        "track-\(track.id)-\(index)"
    }

    private func workHeader(work: String, group: WorkGroup) -> some View {
        let workTracks = Array(tracks[group.range])
        return WorkHeaderRow(
            title: work,
            composer: showsComposers ? group.composer : nil,
            movementCount: workTracks.count,
            duration: workTracks.reduce(0) { $0 + $1.duration }
        )
        .contentShape(.rect)
        .onTapGesture(count: 2) {
            let first = group.range.lowerBound
            play(tracks[first], at: first)
            viewState.navigate(
                to: [.track(tracks[first], isNowPlaying: true)],
                from: columnID
            )
        }
        .accessibilityAction {
            play(tracks[group.range.lowerBound], at: group.range.lowerBound)
        }
        .contextMenu {
            Button("Play Work") {
                player.add(tracks: workTracks, .now)
            }
            Button("Play Work Next") {
                player.add(tracks: workTracks, .next)
            }
            Button("Add Work to Queue") {
                player.add(tracks: workTracks, .last)
            }
        }
    }

    /// - Parameter index: The position among the items, videos included
    private func play(_ track: Track, at index: Int) {
        guard track.isPlayable else { return }
        logger.debug("\(track.id) \(track.title)")
        let trackIndex = items[..<index].count { $0.track != nil }
        player.add(tracks: tracks, .now, playAt: trackIndex)
    }

    private func play(_ video: Video) {
        guard video.streamReady else { return }
        logger.debug("Video \(video.id) \(video.title)")
        #if canImport(AppKit)
            Task {
                await player.play(video: video)
            }
        #endif
    }
}

/// Column widths, as fractions of the row
private struct ColumnWidths {
    let title: CGFloat
    let artist: CGFloat
    let album: CGFloat

    init(showArtist: Bool, showAlbum: Bool) {
        if showArtist && showAlbum {  // Both
            (title, artist, album) = (0.28, 0.28, 0.28)
        } else if showArtist != showAlbum {  // One
            (title, artist, album) = (0.40, 0.40, 0.40)
        } else {  // None
            (title, artist, album) = (0.66, 0.0, 0.0)
        }
    }
}

/// The title of a classical work, above its movements
private struct WorkHeaderRow: View {
    let title: String
    let composer: String?
    let movementCount: Int
    let duration: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            titleText
                .font(.system(size: 12, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 5)
            Text(
                "\(movementCount) movements · \(secondsToHoursMinutesSecondsString(seconds: duration))"
            )
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .layoutPriority(1)
        }
        .padding(.horizontal)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var titleText: Text {
        guard let composer else {
            return Text(title)
        }
        return Text("\(composer): ").foregroundStyle(.secondary) + Text(title)
    }
}

/// A video among the tracks of a playlist
private struct VideoRow: View {
    let video: Video
    let showArtist: Bool
    let showAlbum: Bool
    let rowWidth: CGFloat
    let session: Session

    @Environment(ViewState.self) private var viewState
    @Environment(Offline.self) private var offline
    @Environment(FavoritesState.self) private var favoritesState

    private var widths: ColumnWidths {
        ColumnWidths(showArtist: showArtist, showAlbum: showAlbum)
    }

    var body: some View {
        HStack {
            HStack {
                HStack {
                    if let imageUrl = video.imageUrl(
                        session: session,
                        resolution: 160
                    ) {
                        AsyncImage(url: imageUrl, maxPixelSize: 80)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 30, height: 30)
                            .clipped()
                            .cornerRadius(CORNERRADIUS)
                            .accessibilityHidden(true)
                    } else {
                        Rectangle()
                            .fill(.black)
                            .frame(width: 30, height: 30)
                            .cornerRadius(CORNERRADIUS)
                    }
                    titleTextWithBadges(
                        video.title,
                        badges: video.badgeSymbols(
                            includeVideoIcon: true,
                            isOffline: offline.isVideoOffline(video: video)
                        )
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.trailing, 5)
                .frame(width: rowWidth * widths.title, alignment: .leading)
                .help("\(video.title) – \(video.artists.formArtistString())")
                if showArtist {
                    Text(video.artists.formArtistString())
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 5)
                        .frame(
                            width: rowWidth * widths.artist,
                            alignment: .leading
                        )
                        .help(video.artists.formArtistString())
                }
                if showAlbum {
                    Spacer(minLength: 0)
                        .frame(width: rowWidth * widths.album)
                }
            }
            Group {
                Text(
                    secondsToHoursMinutesSecondsString(seconds: video.duration)
                )
                .lineLimit(1)
                Spacer()
                // Removing is in the context menu
                let isFavorite = favoritesState.contains(video: video)
                Button {
                    logger.debug("Add video to Favorites")
                    favoritesState.add(video: video)
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Add to Library")
                }
                .buttonStyle(.plain)
                .help("Add to Library")
                // Kept in place once added, so the columns stay put
                .opacity(isFavorite ? 0 : 1)
                .disabled(isFavorite)
                .accessibilityHidden(isFavorite)
            }
        }
        .foregroundStyle(video.streamReady ? .primary : .secondary)
        .frame(minHeight: 30)
    }
}

private struct TrackRow: View {
    let track: Track
    let showCover: Bool
    let showsTrackNumber: Bool
    let showArtist: Bool
    let showAlbum: Bool
    let trackNumber: Int?
    let rowWidth: CGFloat
    let isCurrentTrack: Bool
    let isOffline: Bool
    let isFavorite: Bool
    /// Set for a movement of a work whose title is shown above it
    let movementTitle: String?
    let session: Session

    private let widths: ColumnWidths

    @Environment(ViewState.self) private var viewState
    @Environment(Offline.self) private var offline
    @Environment(FavoritesState.self) private var favoritesState

    init(
        track: Track,
        showCover: Bool = false,
        showsTrackNumber: Bool = true,
        showArtist: Bool,
        showAlbum: Bool,
        trackNumber: Int? = nil,
        rowWidth: CGFloat,
        isCurrentTrack: Bool,
        isOffline: Bool,
        isFavorite: Bool,
        movementTitle: String? = nil,
        session: Session
    ) {
        self.track = track
        self.showCover = showCover
        self.showsTrackNumber = showsTrackNumber
        self.showArtist = showArtist
        self.showAlbum = showAlbum
        if let trackNumber = trackNumber {
            self.trackNumber = trackNumber + 1  // To start counting from 1
        } else {
            self.trackNumber = nil
        }
        self.rowWidth = rowWidth
        self.isCurrentTrack = isCurrentTrack
        self.isOffline = isOffline
        self.isFavorite = isFavorite
        self.movementTitle = movementTitle
        self.session = session
        self.widths = ColumnWidths(showArtist: showArtist, showAlbum: showAlbum)
    }

    var body: some View {
        HStack {
            // Every column wraps without a limit, at its own width, and the columns are centred,
            // so text doesn't move around between rows
            HStack {
                HStack(spacing: 10) {
                    leadingIndicator
                    // Long titles wrap, with the version and badges flowing on after the title
                    titleText
                        .lineSpacing(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.trailing, 5)
                .frame(width: rowWidth * widths.title, alignment: .leading)
                .help(movementTitle != nil ? track.title : "")
                if showArtist {
                    Text(track.artists.formArtistString())
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 5)
                        .frame(
                            width: rowWidth * widths.artist,
                            alignment: .leading
                        )
                }
                if showAlbum {
                    Text(track.album.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 5)
                        .frame(
                            width: rowWidth * widths.album,
                            alignment: .leading
                        )
                }
            }
            Group {
                Text(
                    secondsToHoursMinutesSecondsString(seconds: track.duration)
                )
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Spacer()
                // Removing is in the context menu
                Button {
                    logger.debug("Add to Favorites")
                    favoritesState.add(track: track)
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Add to Library")
                }
                .buttonStyle(.plain)
                .help("Add to Library")
                // Kept in place once added, so the columns stay put
                .opacity(isFavorite ? 0 : 1)
                .disabled(isFavorite)
                .accessibilityHidden(isFavorite)
            }
        }
        .foregroundStyle(track.isPlayable ? .primary : .secondary)
        .frame(minHeight: showCover ? 32 : 24)
    }

    /// The cover, the Now Playing waveform or the track number, or a blank in its place without covers and numbers
    @ViewBuilder private var leadingIndicator: some View {
        if showCover {
            ZStack {
                if let coverUrl = track.getCoverUrl(
                    session: session,
                    resolution: 80
                ) {
                    AsyncImage(url: coverUrl, maxPixelSize: 80)
                        .frame(width: 30, height: 30)
                        .cornerRadius(CORNERRADIUS)
                        .accessibilityHidden(true)
                } else {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 30, height: 30)
                        .cornerRadius(CORNERRADIUS)
                }
                if isCurrentTrack {
                    Color.black.opacity(0.45)
                        .frame(width: 30, height: 30)
                        .cornerRadius(CORNERRADIUS)
                    Image(systemName: "waveform.mid")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white)
                        .symbolEffect(
                            .variableColor.iterative
                                .dimInactiveLayers.nonReversing,
                            options: .repeat(.continuous)
                        )
                        .help("Now Playing")
                        .accessibilityLabel("Now Playing")
                        .frame(width: 16, height: 16)
                }
            }
        } else if isCurrentTrack {
            Image(systemName: "waveform.mid")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .symbolEffect(
                    .variableColor.iterative.dimInactiveLayers
                        .nonReversing,
                    options: .repeat(.continuous)
                )
                .help("Now Playing")
                .accessibilityLabel("Now Playing")
                .frame(width: 16, height: 16)
        } else if showsTrackNumber {
            Text("\(trackNumber ?? track.trackNumber)")
                .font(
                    .system(size: 10, weight: .medium).monospaced()
                )
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(.secondary, lineWidth: 1)
                )
        } else {
            // Where the playing track's waveform goes, so the titles line up
            Color.clear
                .frame(width: 16, height: 16)
        }
    }

    private var titleText: Text {
        titleTextWithBadges(
            movementTitle ?? track.title,
            subtitle: track.version,
            badges: track.badgeSymbols(isOffline: isOffline)
        )
    }
}
