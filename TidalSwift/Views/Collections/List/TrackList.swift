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

struct TrackList: View {
    let items: [PlaylistItem]
    private let tracks: [Track]
    let showCover: Bool
    let showAlbumTrackNumber: Bool
    let showsTrackNumbers: Bool
    let showArtist: Bool
    let showAlbum: Bool
    let playlist: Playlist?
    let session: Session
    let player: Player
    private let worksByStart: [Int: WorkGroup]
    private let movementTitles: [Int: String]
    private let showsComposers: Bool
    private let opensTracks: Bool

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(Offline.self) private var offline
    @Environment(LibraryState.self) private var library
    @Environment(\.columnID) private var columnID
    @State private var listWidth: CGFloat = 700
    @State private var selection = CollectionSelection()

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
        groupsWorks: Bool = false,
        opensTracks: Bool = true
    ) {
        self.items = items
        self.opensTracks = opensTracks
        self.tracks = items.compactMap(\.track)
        self.showCover = showCover
        self.showAlbumTrackNumber = showAlbumTrackNumber
        self.showsTrackNumbers = showsTrackNumbers
        self.showArtist = showArtist
        self.showAlbum = showAlbum
        self.playlist = playlist
        self.session = session
        self.player = player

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
                if let track = items[index].track {
                    open(track, scrollsToTarget: false)
                }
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
                            isInLibrary: library.contains(track: track),
                            movementTitle: movementTitles[index],
                            opensLinks: opensTracks,
                            session: session
                        )
                        .selectableListRow(key: key, selection: selection) { scrollsToTarget in
                            open(track, scrollsToTarget: scrollsToTarget)
                        } play: {
                            play(track, at: index)
                            open(track, isNowPlaying: true)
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

    private static func key(for track: Track, at index: Int) -> String {
        "track-\(track.id)-\(index)"
    }

    private func workHeader(work: String, group: WorkGroup) -> some View {
        let first = group.range.lowerBound
        return WorkHeaderRow(
            title: work,
            composer: showsComposers ? group.composer : nil,
            tracks: Array(tracks[group.range]),
            player: player
        ) {
            play(tracks[first], at: first)
            open(tracks[first], isNowPlaying: true)
        }
    }

    private func open(_ track: Track, isNowPlaying: Bool = false, scrollsToTarget: Bool = true) {
        guard opensTracks else { return }
        viewState.navigate(
            to: [.track(track, isNowPlaying: isNowPlaying)],
            from: columnID,
            scrollsToTarget: scrollsToTarget
        )
    }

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
