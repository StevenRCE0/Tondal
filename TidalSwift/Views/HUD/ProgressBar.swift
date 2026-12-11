//
//  ProgressBar.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct ProgressBar: View {
    let player: Player

    @Environment(PlaybackInfo.self) private var playbackInfo
    @Environment(\.colorScheme) private var colorScheme: ColorScheme

    @Binding var isHovered: Bool

    @State private var showsLoading = false

    private static let hotZoneHeight: CGFloat = 8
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
                    .foregroundStyle(PlayerBar.progressTrack)
                Rectangle()
                    .foregroundStyle(PlayerBar.progressFill)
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
            .clipShape(.rect(bottomTrailingRadius: 4))
            .padding(.bottom, Self.hotZoneOverhang)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .contentShape(.rect)
            .onHover { hovering in
                withAnimation(Hover.animation) {
                    isHovered = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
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
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            withAnimation(PlayerBar.loadingAnimation) {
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

struct LoadingSweep: View {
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
