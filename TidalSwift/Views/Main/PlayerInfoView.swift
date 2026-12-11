//
//  PlayerInfoView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 21.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "PlayerInfoView")

private enum PlayerExpansionPanel {
    case devices
    case queue
    case downloads
}

struct PlayerInfoView: View {
    let session: Session
    let player: Player

    @Environment(QueueInfo.self) private var queueInfo
    @Environment(ViewState.self) private var viewState
    @Environment(TidalSwiftAppModel.self) private var appModel
    @Environment(AudioDeviceManager.self) private var audioDeviceManager
    @Environment(DownloadStatus.self) private var downloadStatus
    @Environment(Offline.self) private var offline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var expandedPanel: PlayerExpansionPanel? = nil

    private var isDownloading: Bool {
        offline.isSyncing || !downloadStatus.tasks.isEmpty
    }

    /// All panels have the same height, so switching between them doesn't jump
    private static let expansionPanelHeight: CGFloat = 300
    private static let barHeight: CGFloat = 56

    private var expansionAnimation: Animation? {
        reduceMotion ? nil : .snappy
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 16) {
                HStack(spacing: 2) {
                    PlaybackControls(player: player)
                    queueButton
                }
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)

                NowPlayingCard(player: player, session: session)
                    .frame(maxWidth: 520)
                    .layoutPriority(1)
                    .onTapGesture(count: 2) {
                        if !queueInfo.queue.isEmpty {
                            let track = queueInfo.queue[queueInfo.currentIndex]
                            viewState.navigate(to: [
                                .track(track, isNowPlaying: true)
                            ])
                        }
                    }
                    .contextMenu {
                        if !queueInfo.queue.isEmpty {
                            let track = queueInfo.queue[queueInfo.currentIndex]
                            TrackContextMenu(
                                track: track,
                                session: session,
                                player: player
                            )
                        }
                    }
                    .overlay(alignment: .trailing) {
                        DownloadIndicator(
                            isExpanded: expandedPanel == .downloads
                        ) {
                            withAnimation(expansionAnimation) {
                                expandedPanel =
                                    expandedPanel == .downloads
                                    ? nil : .downloads
                            }
                        }
                        .offset(x: 32)
                    }

                HStack(spacing: 10) {
                    #if canImport(AppKit)
                        deviceButton
                    #endif
                    VolumeControl(player: player)
                }
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(height: Self.barHeight)
            .background(barBackground)
        }
        .background(alignment: .bottom) {
            VStack(spacing: 0) {
                if let expandedPanel {
                    VStack(spacing: 0) {
                        Divider()
                        Group {
                            switch expandedPanel {
                            case .devices:
                                #if canImport(AppKit)
                                    AudioDevicePanelView(player: player)
                                #else
                                    EmptyView()
                                #endif
                            case .queue:
                                QueueExpansionPanelView(
                                    session: session,
                                    player: player
                                )
                            case .downloads:
                                DownloadsPanelView()
                            }
                        }
                        .frame(height: Self.expansionPanelHeight)
                    }
                    .transition(.move(edge: .bottom))
                }
            }
            .padding(.bottom, Self.barHeight)
        }
        .onChange(of: isDownloading) { _, isDownloading in
            if !isDownloading, expandedPanel == .downloads {
                withAnimation(expansionAnimation) {
                    expandedPanel = nil
                }
            }
        }
    }

    private func toggle(_ panel: PlayerExpansionPanel) {
        withAnimation(expansionAnimation) {
            expandedPanel = expandedPanel == panel ? nil : panel
        }
    }

    private var queueButton: some View {
        let isExpanded = expandedPanel == .queue
        return Button {
            toggle(.queue)
        } label: {
            Image(systemName: "list.dash")
                .font(.system(size: 13))
                .foregroundStyle(isExpanded ? .primary : .secondary)
                .playerControl(isActive: isExpanded)
                .accessibilityLabel("Queue")
                .accessibilityAddTraits(isExpanded ? .isSelected : [])
        }
        .buttonStyle(.plain)
        .help("Queue")
    }

    #if canImport(AppKit)
        private var deviceButton: some View {
            let isExpanded = expandedPanel == .devices
            let rateFont = Font.system(size: 10, weight: .medium)
                .monospacedDigit()
            return Button {
                toggle(.devices)
            } label: {
                HStack(spacing: 4) {
                    Image(
                        systemName: audioDeviceManager.isDirectModeEnabled
                            ? "hifispeaker.fill" : "hifispeaker"
                    )
                    .font(.system(size: 12))
                    // Sized for the widest rate, so the button keeps its size as the rate changes
                    Text(verbatim: "000.0 kHz")
                        .font(rateFont)
                        .hidden()
                        .overlay {
                            if let device = audioDeviceManager.activeDevice,
                                device.currentSampleRate > 0
                            {
                                Text(
                                    String(
                                        format: "%.1f kHz",
                                        device.currentSampleRate / 1000.0
                                    )
                                )
                                .font(rateFont)
                            }
                        }
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .medium))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 8)
                .playerControl(isActive: isExpanded, width: nil, bordered: true)
                .accessibilityAddTraits(isExpanded ? .isSelected : [])
            }
            .buttonStyle(.plain)
            .help("Audio Device & Direct Audio Options")
        }
    #endif

    private var barBackground: Color {
        #if canImport(AppKit)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(.secondarySystemBackground)
        #endif
    }
}

/// The player bar's buttons share one size, so a symbol that changes, like play and pause, doesn't move the others.
/// An active one, like shuffle when on or the queue when open, sits in an engraved rectangle.
private struct PlayerControlModifier: ViewModifier {
    static let size: CGFloat = 28

    let isActive: Bool
    let width: CGFloat?
    let bordered: Bool

    func body(content: Content) -> some View {
        content
            .frame(width: width, height: Self.size)
            .foregroundStyle(isActive ? .white : .secondary)
            .overlay {
                if bordered {
                    RoundedRectangle(cornerRadius: 6, style: .circular)
                        .stroke(
                            isActive
                                ? AnyShapeStyle(Color.accentColor)
                                : AnyShapeStyle(
                                    Color.primary.opacity(0.12)
                                ),
                            lineWidth: 1
                        )
                        .padding(2)
                }
            }
            .background {
                if isActive {
                    RoundedRectangle(cornerRadius: 6, style: .circular)
                        .fill(Color.accentColor)
                        .padding(2)
                }
            }
            .contentShape(.rect)
    }
}

extension View {
    fileprivate func playerControl(
        isActive: Bool = false,
        width: CGFloat? = PlayerControlModifier.size,
        bordered: Bool = false
    ) -> some View {
        modifier(
            PlayerControlModifier(
                isActive: isActive,
                width: width,
                bordered: bordered
            )
        )
    }
}

private struct NowPlayingCard: View {
    let player: Player
    let session: Session

    @Environment(QueueInfo.self) private var queueInfo
    @Environment(ViewState.self) private var viewState

    @State private var isCardHovered = false
    @State private var isBarHovered = false
    @State private var isCoverHovered = false

    /// Whether the times show in place of the quality badge
    @State private var isHovered = false

    /// The progress bar's hot zone reaches below the card, where the card itself isn't hovered
    private var isPointerOver: Bool {
        isCardHovered || isBarHovered
    }

    private static let coverSize: CGFloat = 40
    /// Keeps the times just above the progress bar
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
                    // Both sides grow equally, which centres the song info in the card
                    HStack(alignment: .bottom, spacing: 6) {
                        coverView(for: track)
                        PlaybackTimeLabel(end: .elapsed)
                            .opacity(isHovered ? 1 : 0)
                            .padding(.bottom, Self.timeBottomPadding)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(spacing: 1) {
                        HStack(spacing: 4) {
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
                    .padding(.horizontal, 8)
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
                    .padding(.trailing, 8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    Rectangle()
                        .fill(Color.primary.opacity(0.05))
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
                // Moving between the card and the progress bar leaves one just before entering the other
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled else { return }
            }
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = isPointerOver
            }
        }
        .background(cardBackground)
        .clipShape(.rect(cornerRadius: 4))
        // Outside the clip, as its hot zone reaches below the card
        .overlay(alignment: .bottom) {
            if !queueInfo.queue.isEmpty {
                // Starts after the cover, so it doesn't run across it
                ProgressBar(player: player, isHovered: $isBarHovered)
                    .padding(.leading, Self.coverSize)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                // Lies over the progress bar's hot zone, and would leave a gap in it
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
                        .fill(Color.primary.opacity(0.08))
                }
            }
            .frame(width: Self.coverSize, height: Self.coverSize)
            .overlay {
                if isCoverHovered {
                    ZStack {
                        Color.black.opacity(0.45)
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
            withAnimation(.easeInOut(duration: 0.12)) {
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

/// One end of the playback times, shown at the card's bottom corners while it is hovered.
private struct PlaybackTimeLabel: View {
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
        // "elapsed / total", or empty while the duration is unknown
        let parts = playbackInfo.playbackTimeInfo.components(
            separatedBy: " / "
        )
        guard parts.count == 2 else { return "" }
        return end == .elapsed ? parts[0] : parts[1]
    }
}

private struct PlaybackControls: View {
    let player: Player

    @Environment(PlaybackInfo.self) private var playbackInfo
    @Environment(QueueInfo.self) private var queueInfo
    @Environment(ViewState.self) private var viewState

    var body: some View {
        HStack(spacing: 8) {
            Button {
                playbackInfo.shuffle.toggle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 12))
                    .playerControl(isActive: playbackInfo.shuffle)
                    .accessibilityLabel("Shuffle")
                    .accessibilityAddTraits(
                        playbackInfo.shuffle ? .isSelected : []
                    )
                    .help("Shuffle")
            }
            .buttonStyle(.plain)

            HStack(spacing: 2) {
                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 14))
                        .playerControl()
                }
                if playbackInfo.playing {
                    Button {
                        player.pause()
                    } label: {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 16))
                            .playerControl()
                    }
                } else {
                    Button {
                        player.play()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16))
                            .playerControl()
                    }
                }
                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14))
                        .playerControl()
                }
            }
            .buttonStyle(.plain)
            .disabled(queueInfo.queue.isEmpty)

            Button {
                player.playbackInfo.repeatState = player.playbackInfo
                    .repeatState.next()
                logger.debug(
                    "Repeat: \(String(describing: player.playbackInfo.repeatState))"
                )
            } label: {
                Image(
                    systemName: playbackInfo.repeatState == .single
                        ? "repeat.1" : "repeat"
                )
                .font(.system(size: 12))
                .playerControl(isActive: playbackInfo.repeatState != .off)
                .accessibilityLabel("Repeat")
                .accessibilityValue(repeatStateAccessibilityValue)
                .help("Repeat")
            }
            .buttonStyle(.plain)
        }
    }

    private var repeatStateAccessibilityValue: LocalizedStringResource {
        switch playbackInfo.repeatState {
        case .off: "Off"
        case .all: "All"
        case .single: "One"
        }
    }
}

private struct ProgressBar: View {
    let player: Player

    @Environment(PlaybackInfo.self) private var playbackInfo
    @Environment(\.colorScheme) private var colorScheme: ColorScheme

    @Binding var isHovered: Bool

    @State private var showsLoading = false

    /// Taller than the bar itself, so it's easier to hover and grab
    private static let hotZoneHeight: CGFloat = 8
    /// How far the hot zone reaches below the card
    private static let hotZoneOverhang: CGFloat = 4
    private static let barHeight: CGFloat = 3
    private static let hoveredBarHeight: CGFloat = 5

    var body: some View {
        let fraction = Binding(
            get: { playbackInfo.fraction },
            set: { newFraction in
                playbackInfo.fraction = newFraction
                player.seek(to: Double(newFraction))
            }
        )

        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle()
                    .foregroundStyle(Color.primary.opacity(0.10))
                Rectangle()
                    .foregroundStyle(Color.primary.opacity(0.45))
                    .frame(
                        width: geometry.size.width
                            * min(max(playbackInfo.fraction, 0), 1)
                    )
                if showsLoading {
                    LoadingSweep(
                        fraction: min(max(playbackInfo.fraction, 0), 1)
                    )
                    .transition(.opacity)
                }
            }
            .frame(
                height: isHovered ? Self.hoveredBarHeight : Self.barHeight
            )
            // Follows the card's rounded corner
            .clipShape(.rect(bottomTrailingRadius: 4))
            .padding(.bottom, Self.hotZoneOverhang)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .contentShape(.rect)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        // While a new track loads, dragging would only move the bar
                        guard geometry.size.width > 0, playbackInfo.seekable
                        else { return }
                        fraction.wrappedValue = min(
                            max(value.location.x / geometry.size.width, 0),
                            1
                        )
                    }
            )
        }
        .frame(height: Self.hotZoneHeight + Self.hotZoneOverhang)
        .offset(y: Self.hotZoneOverhang)
        .task(id: playbackInfo.loading) {
            if playbackInfo.loading {
                // Short loads, like most seeks, would only make the indicator flash
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            withAnimation(.easeInOut(duration: 0.2)) {
                showsLoading = playbackInfo.loading
            }
        }
        .help(timeInfo)
        .accessibilityRepresentation {
            Slider(value: fraction, in: 0...1) {
                Text("Playback Position")
            }
            .accessibilityValue(timeInfo)
        }
    }

    private var timeInfo: String {
        guard showsLoading else {
            return playbackInfo.playbackTimeInfo
        }
        return playbackInfo.playbackTimeInfo.isEmpty
            ? "Loading" : "\(playbackInfo.playbackTimeInfo) (Loading)"
    }
}

private struct LoadingSweep: View {
    let fraction: CGFloat

    @Environment(\.colorScheme) private var colorScheme: ColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var start = Date.now

    private let sweepDuration = 1.2
    private let pulseDuration = 1.6
    private let highlightOpacity = 0.65

    var body: some View {
        let highlight = Color.playbackProgressBarForeground(for: colorScheme)
            .opacity(highlightOpacity)

        TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            GeometryReader { geometry in
                let width = geometry.size.width
                if reduceMotion {
                    // Pulses the unplayed part instead of moving across the bar
                    let phase =
                        elapsed.truncatingRemainder(dividingBy: pulseDuration)
                        / pulseDuration
                    Rectangle()
                        .foregroundStyle(highlight)
                        .opacity(0.5 - 0.5 * cos(2 * .pi * phase))
                        .frame(width: width * (1 - fraction))
                        .offset(x: width * fraction)
                } else {
                    let bandWidth = width / 3
                    let progress =
                        elapsed.truncatingRemainder(dividingBy: sweepDuration)
                        / sweepDuration
                    LinearGradient(
                        colors: [.clear, highlight, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: bandWidth)
                    .offset(x: -bandWidth + progress * (width + bandWidth))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct VolumeControl: View {
    let player: Player

    @Environment(PlaybackInfo.self) private var playbackInfo

    var body: some View {
        @Bindable var playbackInfo = playbackInfo

        HStack(spacing: 4) {
            Button(action: player.toggleMute) {
                // The speaker stays put as its waves change
                speakerSymbol
                    .frame(width: 20, alignment: .leading)
                    .playerControl()
                    .accessibilityLabel("Mute")
                    .accessibilityAddTraits(
                        playbackInfo.volume == 0 ? .isSelected : []
                    )
            }
            .buttonStyle(.plain)
            Slider(value: $playbackInfo.volume, in: 0...1) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.small)
            .tint(.secondary)
            .frame(minWidth: 80, idealWidth: 120)
            .frame(height: 30)
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private var speakerSymbol: some View {
        if playbackInfo.volume > 0.66 {
            Image(systemName: "speaker.3.fill")
        } else if playbackInfo.volume > 0.33 {
            Image(systemName: "speaker.2.fill")
        } else if playbackInfo.volume > 0 {
            Image(systemName: "speaker.1.fill")
        } else {
            Image(systemName: "speaker.fill")  // or 􀊣
        }
    }
}

private struct QueueExpansionPanelView: View {
    unowned let session: Session
    unowned let player: Player

    @Environment(QueueInfo.self) private var queueInfo

    private var panelBackground: Color {
        #if canImport(AppKit)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(.systemBackground)
        #endif
    }

    private var totalDuration: Int {
        queueInfo.queue.reduce(0) { $0 + $1.duration }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Queue")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(
                    "\(queueInfo.queue.count) \(queueInfo.queue.count == 1 ? "Track" : "Tracks") • \(secondsToHoursMinutesSecondsString(seconds: totalDuration))"
                )
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)

                Spacer()

                Button("Clear") {
                    player.clearQueue(leavingCurrent: true)
                }
                .controlSize(.small)
                .disabled(queueInfo.queue.count <= 1)
            }

            if queueInfo.queue.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    Text("Queue is empty")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(
                            Array(queueInfo.queue.enumerated()),
                            id: \.offset
                        ) {
                            index,
                            track in
                            let isCurrent = index == queueInfo.currentIndex
                            HStack(spacing: 10) {
                                if isCurrent {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 18)
                                } else {
                                    Text("\(index + 1)")
                                        .font(
                                            .system(size: 11).monospacedDigit()
                                        )
                                        .foregroundStyle(.secondary)
                                        .frame(width: 18)
                                }

                                Text(track.title)
                                    .font(
                                        .system(
                                            size: 12,
                                            weight: isCurrent
                                                ? .semibold : .regular
                                        )
                                    )
                                    .lineLimit(1)

                                Text(track.artists.formArtistString())
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                Text(
                                    secondsToHoursMinutesSecondsString(
                                        seconds: track.duration
                                    )
                                )
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)

                                Button {
                                    player.removeTrack(atIndex: index)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(
                                            .system(size: 10, weight: .medium)
                                        )
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove from Queue")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(
                                    cornerRadius: 5,
                                    style: .continuous
                                )
                                .fill(
                                    isCurrent
                                        ? Color.primary.opacity(0.06)
                                        : Color.clear
                                )
                            )
                            .opacity(
                                player.playbackInfo.repeatState == .single
                                    && !isCurrent ? 0.5 : 1
                            )
                            .contentShape(.rect)
                            .onTapGesture(count: 2) {
                                player.play(atIndex: index)
                            }
                            .contextMenu {
                                TrackContextMenu(
                                    track: track,
                                    session: session,
                                    player: player
                                )
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(panelBackground)
    }
}
