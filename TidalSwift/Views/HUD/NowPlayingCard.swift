import SwiftUI
import TidalSwiftLib

struct NowPlayingCard: View {
    let player: Player

    @Environment(QueueInfo.self) private var queueInfo
    @Environment(ViewState.self) private var viewState
    @Environment(AccountBrowser.self) private var browser
    @Environment(TidalSwiftAppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

    @State private var isCardHovered = false
    @State private var isBarHovered = false
    @State private var isCoverHovered = false

    @State private var isHovered = false

    private var isPointerOver: Bool {
        isCardHovered || isBarHovered
    }

    private static let coverSize: CGFloat = 40
    private static let timeBottomPadding: CGFloat = 5

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                if let track = queueInfo.currentItem {
                    HStack(alignment: .bottom, spacing: PlayerBar.coverSpacing)
                    {
                        coverView(for: track)
                        PlaybackTimeLabel(end: .elapsed)
                            .opacity(isHovered ? 1 : 0)
                            .dimsInInactiveWindow()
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
                        Text(subtitle(for: track))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .dimsInInactiveWindow()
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
                    .dimsInInactiveWindow()
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.trailing, PlayerBar.infoPadding)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    Rectangle()
                        .fill(Artwork.placeholder)
                        .frame(width: 40, height: 40)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 14))
                                .foregroundStyle(
                                    PlayerBar.placeholderIconStyle(
                                        for: colorScheme
                                    )
                                )
                                .dimsInInactiveWindow()
                        }
                    Spacer()
                    Text("Not Playing")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .dimsInInactiveWindow()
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
        .background(PlayerCardBackground())
        .clipShape(.rect(cornerRadius: 4))
        .overlay {
            InnerShadowView()
        }
        .overlay(alignment: .bottom) {
            if !queueInfo.queue.isEmpty {
                ProgressBar(player: player, isHovered: $isBarHovered)
                    .dimsInInactiveWindow()
                    .padding(.leading, Self.coverSize)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Artwork.border, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private func coverView(for track: MediaTrack) -> some View {
        Button {
            if let otherOwnerID {
                appModel.showWindow(for: otherOwnerID, using: openWindow)
            } else if let album = track.album {
                viewState.navigate(to: [
                    .album(album),
                    .track(track, isNowPlaying: true),
                ])
            } else {
                viewState.navigate(to: [.track(track, isNowPlaying: true)])
            }
        } label: {
            Group {
                if let coverUrlSmall = coverURL(for: track) {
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
                        Image(
                            systemName: otherOwnerID != nil
                                ? "arrow.up.right.bottomleft.rectangle"
                                : "arrow.up.right"
                        )
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    }
                    .transition(.opacity)
                }
            }
            .clipped()
            .contentShape(.rect)
            .accessibilityLabel(coverHelp)
            .help(coverHelp)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Hover.animation) {
                isCoverHovered = hovering
            }
        }
    }

    private var otherOwnerID: StreamingAccount.ID? {
        player.ownerAccountID.flatMap { $0 == browser.accountID ? nil : $0 }
    }

    private var ownerName: String {
        otherOwnerID.flatMap { appModel.accounts.account($0)?.displayName }
            ?? "Another account"
    }

    private func subtitle(for track: MediaTrack) -> String {
        if otherOwnerID != nil {
            return player.playbackInfo.playing
                ? "\(ownerName) is playing" : "On \(ownerName)"
        }
        return [track.artists.formArtistString(), track.album?.title]
            .compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " – ")
    }

    private var coverHelp: String {
        otherOwnerID != nil ? "Show \(ownerName)" : "Show song in album"
    }

    private func coverURL(for track: MediaTrack) -> URL? {
        let owner =
            otherOwnerID.flatMap { appModel.models[$0]?.browser } ?? browser
        return owner.artworkURL(track.album?.artwork, size: 320)
    }

    private func trackToolTipString(for track: MediaTrack) -> String {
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
