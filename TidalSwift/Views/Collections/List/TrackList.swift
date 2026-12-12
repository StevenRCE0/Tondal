//
//  TrackList.swift
//  SwiftUI Player
//
//  Created by Melvin Gundlach on 02.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import UniformTypeIdentifiers

private let logger = Logger(category: "TrackList")

struct TrackList: View {
    let items: [MediaPlaylistEntry]
    private let tracks: [MediaTrack]
    let showCover: Bool
    let showAlbumTrackNumber: Bool
    let showsTrackNumbers: Bool
    let showArtist: Bool
    let showAlbum: Bool
    let playlist: MediaPlaylist?
    let player: Player
    private let worksByStart: [Int: WorkGroup]
    private let movementTitles: [Int: String]
    private let showsComposers: Bool
    private let opensTracks: Bool
    private let editing: Binding<[MediaPlaylistEntry]>?

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(Offline.self) private var offline: Offline?
    @Environment(LibraryState.self) private var library
    @Environment(\.columnID) private var columnID
    @State private var listWidth: CGFloat = 700
    @State private var selection = CollectionSelection()
    @State private var draggedID: MediaPlaylistEntry.ID?

    init(
        tracks: [MediaTrack],
        showCover: Bool,
        showAlbumTrackNumber: Bool,
        showArtist: Bool,
        showAlbum: Bool,
        playlist: MediaPlaylist?,
        player: Player,
        groupsWorks: Bool = false,
        showsTrackNumbers: Bool = true
    ) {
        self.init(
            items: tracks.map { MediaPlaylistEntry(id: .init($0.id.description), item: .track($0)) },
            showCover: showCover,
            showAlbumTrackNumber: showAlbumTrackNumber,
            showsTrackNumbers: showsTrackNumbers,
            showArtist: showArtist,
            showAlbum: showAlbum,
            playlist: playlist,
            player: player,
            groupsWorks: groupsWorks
        )
    }

    init(
        items: [MediaPlaylistEntry],
        showCover: Bool,
        showAlbumTrackNumber: Bool,
        showsTrackNumbers: Bool = true,
        showArtist: Bool,
        showAlbum: Bool,
        playlist: MediaPlaylist?,
        player: Player,
        groupsWorks: Bool = false,
        opensTracks: Bool = true,
        editing: Binding<[MediaPlaylistEntry]>? = nil
    ) {
        self.items = items
        self.opensTracks = opensTracks
        self.editing = editing
        self.tracks = items.compactMap(\.item.track)
        self.showCover = showCover
        self.showAlbumTrackNumber = showAlbumTrackNumber
        self.showsTrackNumbers = showsTrackNumbers
        self.showArtist = showArtist
        self.showAlbum = showAlbum
        self.playlist = playlist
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

    private var shownItems: [MediaPlaylistEntry] {
        editing?.wrappedValue ?? items
    }

    private var isEditing: Bool {
        editing != nil
    }

    var body: some View {
        let items = shownItems
        let rowIDs = Self.rowIDs(for: items)
        let inspectedTrackIds = Set(
            viewState.stack.compactMap {
                $0.viewType == .track ? $0.track?.id : nil
            }
        )
        let currentTrackId = queueInfo.currentItem?.id
        let keys = items.indices.map { index in
            items[index].item.track.map { _ in Self.key(for: rowIDs[index]) }
        }
        let navigation = CollectionNavigation(
            keys: keys,
            values: items.map(\.item.track),
            openKey: items.indices.first { index in
                items[index].item.track.map { inspectedTrackIds.contains($0.id) }
                    ?? false
            }.flatMap { keys[$0] },
            open: { index in
                if let track = items[index].item.track {
                    open(track, scrollsToTarget: false)
                }
            }
        )
        LazyVStack(spacing: 0) {
            ForEach(Array(zip(items.indices, rowIDs)), id: \.1) { index, rowID in
                let item = items[index]
                Group {
                    switch item.item {
                    case .track(let track):
                        let key = Self.key(for: rowID)
                        if !isEditing, let group = worksByStart[index],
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
                            isOffline: offline?.isOffline(track: track.id) ?? false,
                            isInLibrary: !library.isEditable || library.contains(track.id),
                            movementTitle: movementTitles[index],
                            opensLinks: opensTracks,
                            editing: rowEditing(for: item)
                        )
                        .selectableListRow(key: key, selection: selection, isEnabled: !isEditing) { scrollsToTarget in
                            open(track, scrollsToTarget: scrollsToTarget)
                        } play: {
                            play(track, at: index)
                            open(track, isNowPlaying: true)
                        }
                        .contextMenu {
                            if isEditing {
                                editingMenu(for: item)
                            } else {
                                TrackContextMenu(
                                    track: track,
                                    indexInPlaylist: playlist != nil ? index : nil,
                                    playlist: playlist,
                                    collectionKey: key,
                                    player: player
                                )
                            }
                        }
                    case .video(let video):
                        VideoRow(
                            video: video,
                            showArtist: showArtist,
                            showAlbum: showAlbum,
                            rowWidth: listWidth,
                            editing: rowEditing(for: item)
                        )
                        .contentShape(.rect)
                        .onTapGesture(count: 2) {
                            if !isEditing {
                                play(video)
                            }
                        }
                        .accessibilityAction {
                            play(video)
                        }
                        .contextMenu {
                            if isEditing {
                                editingMenu(for: item)
                            } else {
                                VideoContextMenu(
                                    video: video,
                                    indexInPlaylist: playlist != nil ? index : nil,
                                    playlist: playlist,
                                    player: player
                                )
                            }
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    Divider()
                }
                .opacity(draggedID == item.id ? 0.4 : 1)
                .onDrop(
                    of: [.text],
                    delegate: ListReorderDropDelegate(
                        targetID: item.id,
                        items: editing ?? .constant(items),
                        draggedID: $draggedID
                    )
                )
            }
        }
        .onDrop(of: [.text], isTargeted: nil) { _ in
            guard draggedID != nil else { return false }
            draggedID = nil
            return true
        }
        .onChange(of: isEditing) {
            draggedID = nil
            selection.follow(openKey: nil)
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

    private static func key(for rowID: String) -> String {
        "track-\(rowID)"
    }

    private static func rowIDs(for items: [MediaPlaylistEntry]) -> [String] {
        var seen: [String: Int] = [:]
        return items.map { item in
            let id = item.id.value
            let count = seen[id, default: 0]
            seen[id] = count + 1
            return count == 0 ? id : "\(id)#\(count)"
        }
    }

    private func rowEditing(for item: MediaPlaylistEntry) -> RowEditing? {
        guard let editing else { return nil }
        return RowEditing(
            remove: {
                withAnimation(Expansion.animation) {
                    editing.wrappedValue.removeAll { $0.id == item.id }
                }
            },
            drag: {
                draggedID = item.id
                return NSItemProvider(object: item.id.value as NSString)
            },
            dragPreviewTitle: item.item.title
        )
    }

    @ViewBuilder
    private func editingMenu(for item: MediaPlaylistEntry) -> some View {
        if let editing {
            Button("Move to Top") {
                move(item, in: editing, toTop: true)
            }
            .disabled(editing.wrappedValue.first?.id == item.id)
            Button("Move to Bottom") {
                move(item, in: editing, toTop: false)
            }
            .disabled(editing.wrappedValue.last?.id == item.id)
            Divider()
            Button("Remove from Playlist", role: .destructive) {
                rowEditing(for: item)?.remove()
            }
        }
    }

    private func move(_ item: MediaPlaylistEntry, in editing: Binding<[MediaPlaylistEntry]>, toTop: Bool) {
        guard let index = editing.wrappedValue.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(Expansion.animation) {
            let moved = editing.wrappedValue.remove(at: index)
            if toTop {
                editing.wrappedValue.insert(moved, at: 0)
            } else {
                editing.wrappedValue.append(moved)
            }
        }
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

    private func open(_ track: MediaTrack, isNowPlaying: Bool = false, scrollsToTarget: Bool = true) {
        guard opensTracks else { return }
        viewState.navigate(
            to: [.track(track, isNowPlaying: isNowPlaying)],
            from: columnID,
            scrollsToTarget: scrollsToTarget
        )
    }

    private func play(_ track: MediaTrack, at index: Int) {
        guard track.isPlayable else { return }
        logger.debug("\(track.id) \(track.title)")
        let trackIndex = items[..<index].count { $0.item.track != nil }
        player.add(tracks: tracks, .now, playAt: trackIndex)
    }

    private func play(_ video: MediaVideo) {
        guard video.availability.isPlayable else { return }
        logger.debug("Video \(video.id) \(video.title)")
        #if canImport(AppKit)
            Task {
                await player.play(video: video)
            }
        #endif
    }
}
