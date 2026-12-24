import SwiftUI

struct QueueExpansionPanelView: View {
    unowned let player: Player

    @Environment(QueueInfo.self) private var queueInfo
    @Environment(AccountBrowser.self) private var browser

    @State private var isQueueScrollAtTop = true

    private var panelBackground: Color {
        #if canImport(AppKit)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(.systemBackground)
        #endif
    }

    private var totalDuration: Int {
        Int(queueInfo.queue.reduce(0) { $0 + $1.duration })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Popover.sectionSpacing) {
            HStack(spacing: Popover.contentSpacing) {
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
            .padding(.top, Popover.padding)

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
                    LazyVStack(spacing: ListRow.listSpacing) {
                        ForEach(
                            Array(queueInfo.queue.enumerated()),
                            id: \.offset
                        ) {
                            index,
                            track in
                            let isCurrent = index == queueInfo.currentIndex
                            HStack(spacing: ListRow.spacing) {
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
                                        seconds: Int(track.duration.rounded())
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
                            .padding(.horizontal, ListRow.horizontalPadding)
                            .padding(.vertical, ListRow.verticalPadding)
                            .background(
                                RoundedRectangle(
                                    cornerRadius: 5,
                                    style: .continuous
                                )
                                .fill(
                                    isCurrent
                                        ? Hover.fill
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
                                if browser.ownsPlayer {
                                    TrackContextMenu(
                                        track: track,
                                        player: player
                                    )
                                }
                            }
                        }
                    }
                    .padding(.trailing, 8)
                }
                .onScrollGeometryChange(
                    for: Bool.self,
                ) { scrollGeometry in
                    scrollGeometry.contentOffset.y.isLessThanOrEqualTo(.zero)
                } action: { oldValue, newValue in
                    if oldValue != newValue {
                        isQueueScrollAtTop = newValue
                    }
                }
                .contentMargins(.bottom, Panel.contentSpacing)
                .padding(.trailing, -8)
                .overlay(alignment: .top) {
                    if !isQueueScrollAtTop {
                        Divider()
                            .padding(.horizontal, -Popover.padding)
                    }
                }
            }
        }
        .padding(.horizontal, Popover.padding)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(panelBackground)
    }
}
