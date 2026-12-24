import SwiftUI
import TidalSwiftLib

enum PlayerExpansionPanel {
    case devices
    case queue
    case downloads
}

struct PlayerInfoView: View {
    let player: Player

    @Environment(QueueInfo.self) private var queueInfo
    @Environment(ViewState.self) private var viewState
    @Environment(TidalSwiftAppModel.self) private var appModel
    @Environment(AccountBrowser.self) private var browser
    @Environment(\.openWindow) private var openWindow
    @Environment(AudioDeviceManager.self) private var audioDeviceManager
    @Environment(SonosManager.self) private var sonosManager
    @Environment(DownloadStatus.self) private var downloadStatus: DownloadStatus?
    @Environment(Offline.self) private var offline: Offline?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive

    @State private var expandedPanel: PlayerExpansionPanel? = nil

    private var isDownloading: Bool {
        offline?.isSyncing == true || downloadStatus?.tasks.isEmpty == false
    }

    private static let expansionPanelHeight: CGFloat = 300
    private static let barHeight: CGFloat = 56
    private static var shadowExtent: CGFloat {
        PlayerBar.panelDominantShadow.blur * 3
    }

    private var expansionAnimation: Animation? {
        reduceMotion ? nil : Expansion.animation
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            PlayerBarLayout(spacing: PlayerBar.sectionSpacing, maxCenterWidth: PlayerBar.cardMaxWidth) {
                HStack(spacing: 0) {
                    HStack(spacing: PlayerBar.controlSpacing) {
                        PlaybackControls(player: player)
                        queueButton
                    }
                    .fixedSize()
                    Spacer(minLength: PlayerBar.groupSpacing)
                    ActivityIndicator(
                        isDownloadsExpanded: expandedPanel == .downloads
                    ) {
                        withAnimation(expansionAnimation) {
                            expandedPanel =
                                expandedPanel == .downloads
                                ? nil : .downloads
                        }
                    }
                    .fixedSize()
                    .dimsInInactiveWindow()
                }
                .frame(maxWidth: .infinity)

                NowPlayingCard(player: player)
                    .onTapGesture(count: 2) {
                        if let ownerID = player.ownerAccountID, ownerID != browser.accountID {
                            appModel.showWindow(for: ownerID, using: openWindow)
                        } else if let track = queueInfo.currentItem {
                            viewState.navigate(to: [
                                .track(track, isNowPlaying: true)
                            ])
                        }
                    }
                    .contextMenu {
                        if browser.ownsPlayer, let track = queueInfo.currentItem {
                            TrackContextMenu(
                                track: track,
                                player: player
                            )
                        }
                    }

                HStack(spacing: PlayerBar.groupSpacing) {
                    #if canImport(AppKit)
                        deviceButton
                    #endif
                    VolumeControl(player: player)
                }
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, PlayerBar.horizontalPadding)
            .padding(.vertical, PlayerBar.verticalPadding)
            .frame(height: Self.barHeight)
            .background(barBackground)
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents()
        }
        .background(alignment: .top) {
            ZStack(alignment: .bottom) {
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
                                QueueExpansionPanelView(player: player)
                            case .downloads:
                                DownloadsPanelView()
                            }
                        }
                        .frame(height: Self.expansionPanelHeight)
                    }
                    .background {
                        Rectangle()
                            .fill(panelBackground)
                            .padding(.horizontal, -Self.shadowExtent)
                            .shadow(
                                color: PlayerBar.panelDominantShadow.colour,
                                radius: PlayerBar.panelDominantShadow.blur
                            )
                    }
                    .padding(.top, Self.shadowExtent)
                    .transition(.move(edge: .bottom))
                }
            }
            .frame(maxWidth: .infinity, alignment: .bottom)
            .clipped()
            .fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.top) { $0[.bottom] }
            .allowsHitTesting(expandedPanel != nil)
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
                HStack(spacing: Inline.spacing) {
                    if let sonosGroup = sonosManager.activeGroup {
                        Image(systemName: sonosGroup.iconName)
                            .font(.system(size: 12))
                        Text(sonosGroup.compactName)
                            .font(rateFont)
                            .lineLimit(1)
                            .foregroundStyle(
                                PlayerBar.labelStyle(
                                    for: colorScheme,
                                    isActive: isExpanded && appearsActive
                                )
                            )
                    } else {
                        Image(
                            systemName: audioDeviceManager.isDirectModeEnabled
                                ? "hifispeaker.fill" : "hifispeaker"
                        )
                        .font(.system(size: 12))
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
                            .foregroundStyle(
                                PlayerBar.labelStyle(
                                    for: colorScheme,
                                    isActive: isExpanded && appearsActive
                                )
                            )
                    }
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .medium))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, PlayerBar.controlPadding)
                .playerControl(isActive: isExpanded, width: nil, bordered: true)
                .accessibilityAddTraits(isExpanded ? .isSelected : [])
            }
            .buttonStyle(.plain)
            .help("Audio Device & Direct Audio Options")
        }
    #endif

    private var panelBackground: Color {
        #if canImport(AppKit)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(.systemBackground)
        #endif
    }

    private var barBaseColor: Color {
        #if canImport(AppKit)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(.secondarySystemBackground)
        #endif
    }

    private var barBackground: some View {
        ZStack {
            barBaseColor
            if appearsActive {
                PlayerBar.surfaceGradient(for: colorScheme)
            }
        }
        .overlay(alignment: .top) {
            if appearsActive {
                PlayerBar.surfaceTopHighlight(for: colorScheme)
                    .frame(height: 1)
            }
        }
    }
}
