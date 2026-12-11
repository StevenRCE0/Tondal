//
//  NowPlayingCard.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct NowPlayingCard: View {
    let player: Player
    let session: Session

    @Environment(QueueInfo.self) private var queueInfo
    @Environment(ViewState.self) private var viewState

    @State private var isCardHovered = false
    @State private var isBarHovered = false
    @State private var isCoverHovered = false

    @State private var isHovered = false

    private var isPointerOver: Bool {
        isCardHovered || isBarHovered
    }

    private static let coverSize: CGFloat = 40
    private static let timeBottomPadding: CGFloat = 5

    private var cardBackground: Color {
        #if canImport(AppKit)
            Color(nsColor: .controlBackgroundColor)
        #else
            Color(.secondarySystemBackground)
        #endif
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                if !queueInfo.queue.isEmpty {
                    let track = queueInfo.queue[queueInfo.currentIndex]
                    HStack(alignment: .bottom, spacing: PlayerBar.coverSpacing) {
                        coverView(for: track)
                        PlaybackTimeLabel(end: .elapsed)
                            .opacity(isHovered ? 1 : 0)
                            .padding(.bottom, Self.timeBottomPadding)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(spacing: 1) {
                        HStack(spacing: Inline.spacing) {
                            Text(track.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            if let version = track.version {
                                Text(version)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .layoutPriority(-1)
                            }
                        }
                        Text(
                            "\(track.artists.formArtistString()) – \(track.album.title)"
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    .help(trackToolTipString(for: track))
                    .padding(.horizontal, PlayerBar.infoPadding)
                    .layoutPriority(1)

                    ZStack(alignment: .trailing) {
                        Text(player.currentQualityString())
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .opacity(isHovered ? 0 : 1)
                            .help(
                                "Current Quality (Max: \(player.maxQualityString()))"
                            )
                        PlaybackTimeLabel(end: .total)
                            .opacity(isHovered ? 1 : 0)
                            .padding(.bottom, Self.timeBottomPadding)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .padding(.trailing, PlayerBar.infoPadding)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    Rectangle()
                        .fill(Artwork.placeholder)
                        .frame(width: 40, height: 40)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 14))
                                .foregroundStyle(.tertiary)
                        }
                    Spacer()
                    Text("Not Playing")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Color.clear.frame(width: 40, height: 40)
                }
            }
            .frame(height: 40)
        }
        .onHover { isCardHovered = $0 }
        .task(id: isPointerOver) {
            if !isPointerOver {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled else { return }
            }
            withAnimation(Hover.animation) {
                isHovered = isPointerOver
            }
        }
        .background(cardBackground)
        .clipShape(.rect(cornerRadius: 4))
        .overlay(alignment: .bottom) {
            if !queueInfo.queue.isEmpty {
                ProgressBar(player: player, isHovered: $isBarHovered)
                    .padding(.leading, Self.coverSize)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Artwork.border, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private func coverView(for track: Track) -> some View {
        Button {
            viewState.navigate(to: [
                .album(id: track.album.id, album: track.album),
                .track(track, isNowPlaying: true),
            ])
        } label: {
            Group {
                if let coverUrlSmall = track.getCoverUrl(
                    session: session,
                    resolution: 320
                ) {
                    AsyncImage(url: coverUrlSmall, maxPixelSize: 120)
                } else {
                    Rectangle()
                        .fill(Artwork.placeholder)
                }
            }
            .frame(width: Self.coverSize, height: Self.coverSize)
            .overlay {
                if isCoverHovered {
                    ZStack {
                        Artwork.scrim
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .transition(.opacity)
                }
            }
            .clipped()
            .contentShape(.rect)
            .accessibilityLabel("Show song in album")
            .help("Show song in album")
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Hover.animation) {
                isCoverHovered = hovering
            }
        }
    }

    private func trackToolTipString(for track: Track) -> String {
        var s = track.title
        if let version = track.version {
            s += " (\(version))"
        }
        s += " – \(track.artists.formArtistString())"
        return s
    }
}

struct PlaybackTimeLabel: View {
    enum End {
        case elapsed
        case total
    }

    let end: End

    @Environment(PlaybackInfo.self) private var playbackInfo

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 9, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }

    private var text: String {
        let parts = playbackInfo.playbackTimeInfo.components(
            separatedBy: " / "
        )
        guard parts.count == 2 else { return "" }
        return end == .elapsed ? parts[0] : parts[1]
    }
}
