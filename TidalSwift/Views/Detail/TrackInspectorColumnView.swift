//
//  TrackInspectorColumnView.swift
//  TidalSwift
//
//  Created by Antigravity on 08.12.26.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "TrackInspectorColumnView")

private enum TrackInspectorTab: String, CaseIterable, Identifiable {
	case lyrics
	case credits
	case info
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .lyrics: return "Lyrics"
		case .credits: return "Credits"
		case .info: return "Info"
		}
	}
}

struct TrackInspectorColumnView: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(QueueInfo.self) private var queueInfo
	@Environment(PlaybackInfo.self) private var playbackInfo
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(\.columnIndex) private var columnIndex
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	
	/// The tab the user picked, kept even while it falls back to Credits for a track without lyrics
	@AppStorage("TrackInspectorTab") private var chosenTab: TrackInspectorTab = .lyrics
	@State private var loadingState: LoadingState = .loading
	@State private var lyrics: String?
	@State private var syncedLines: [SyncedLyricsLine]?
	/// The track the loaded lyrics belong to, which lags behind `track` while the next ones load
	@State private var lyricsTrackID: Int?
	/// Tells the player which view follows the lyrics
	@State private var lyricsOwner = UUID()
	
	private var track: Track? {
		viewState.view(at: columnIndex)?.track
	}
	
	private var isCurrentlyPlayingTrack: Bool {
		guard let track else { return false }
		return queueInfo.currentItem == track
	}
	
	/// Only once they're loaded, so the tab doesn't flicker while they load
	private var lyricsUnavailable: Bool {
		guard let track else { return false }
		return lyricsTrackID == track.id && lyrics == nil
	}
	
	private var selectedTab: TrackInspectorTab {
		chosenTab == .lyrics && lyricsUnavailable ? .credits : chosenTab
	}
	
	private var tabSelection: Binding<TrackInspectorTab> {
		Binding {
			selectedTab
		} set: { tab in
			chosenTab = tab
		}
	}
	
	private var isNowPlayingPane: Bool {
		viewState.view(at: columnIndex)?.isNowPlaying ?? false
	}
	
	/// What the player needs to highlight the sung line: set while the current track's synced lyrics are visible
	private var lyricsFollowing: LyricsFollowing? {
		guard selectedTab == .lyrics, let track, isCurrentlyPlayingTrack,
			  lyricsTrackID == track.id, let syncedLines, !syncedLines.isEmpty else {
			return nil
		}
		return LyricsFollowing(trackID: track.id, lineTimes: syncedLines.map(\.time))
	}
	
	var body: some View {
		if let track {
			VStack(spacing: 0) {
				ColumnHeaderBar(title: track.title) {
					HStack(spacing: 4) {
						Text("By")
							.foregroundStyle(.secondary)
						HeaderArtistsLink(artists: track.artists)
						
						Text("included in")
							.foregroundStyle(.secondary)
						
						Button {
							viewState.navigate(
								to: [.album(id: track.album.id, album: track.album)],
								from: columnIndex
							)
						} label: {
							Text(track.album.title)
								.foregroundStyle(.primary)
						}
						.buttonStyle(.plain)
					}
					.font(.system(size: 12))
					.lineLimit(1)
				} trailingContent: {
					ViewThatFits(in: .horizontal) {
						HStack(spacing: 12) {
							playButton(for: track)
							favoriteButton(for: track)
							tabPicker
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HStack(spacing: 12) {
							tabPicker
							HeaderMoreMenu {
								playButton(for: track)
								favoriteButton(for: track)
							}
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HStack(spacing: 12) {
							tabMenuPicker
							HeaderMoreMenu {
								playButton(for: track)
								favoriteButton(for: track)
							}
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HeaderMoreMenu {
							playButton(for: track)
							favoriteButton(for: track)
							Divider()
							Picker("Track Inspector", selection: tabSelection) {
								tabOptions
							}
							.pickerStyle(.inline)
						}
					}
				}
				
				if selectedTab == .lyrics {
					// Only the lyrics scroll on their own, to the line that's sung
					ScrollViewReader { proxy in
						ScrollView {
							VStack(spacing: 0) {
								// The very top, padding included, which line 0 isn't
								Color.clear
									.frame(height: 0)
									.id(Self.lyricsTopID)
								tabContent {
									lyricsSection(for: track)
								}
							}
						}
						.scrollIndicators(.hidden)
						.onChange(of: playbackInfo.activeLyricsLine) { _, _ in
							scrollToActiveLine(using: proxy, animated: true)
						}
						// Covers the lyrics loading, the track becoming the current one and coming back to the tab
						.onChange(of: lyricsFollowing, initial: true) { _, _ in
							scrollToActiveLine(using: proxy, animated: false)
						}
					}
				} else {
					ScrollView {
						tabContent {
							if selectedTab == .credits {
								// Embedded, so it has no scroll view, title or padding of its own
								CreditsView(session: session, track: track, embedded: true)
							} else {
								infoSection(for: track)
							}
						}
					}
				}
			}
			// Outside the lyrics, so leaving their tab stops following them too
			.onChange(of: lyricsFollowing, initial: true) { _, following in
				if let following {
					player.followLyrics(ofTrack: following.trackID, lineTimes: following.lineTimes, owner: lyricsOwner)
				} else {
					player.stopFollowingLyrics(owner: lyricsOwner)
				}
			}
			.task(id: track.id) {
				await fetchLyrics(for: track)
			}
			.onDisappear {
				player.stopFollowingLyrics(owner: lyricsOwner)
			}
		} else {
			Spacer()
		}
	}
	
	private static let lyricsTopID = "lyricsTop"
	
	private func tabContent<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
		VStack(alignment: .leading, spacing: 16) {
			content()
			Spacer(minLength: 0)
		}
		// A scroll view centers content narrower than itself, so the lyrics and info fill the width
		.frame(maxWidth: .infinity, alignment: .leading)
		.columnContentPadding()
	}
	
	@ViewBuilder
	private func playButton(for track: Track) -> some View {
		if isNowPlayingPane && isCurrentlyPlayingTrack {
			Image(systemName: "waveform.mid")
				.font(.system(size: 13, weight: .medium))
				.foregroundStyle(Color.accentColor)
                .symbolEffect(.variableColor.iterative.dimInactiveLayers.nonReversing, options: .repeat(.continuous))
				.fixedSize(horizontal: true, vertical: false)
				.help("Now Playing")
				.accessibilityLabel("Now Playing")
		} else {
			HeaderPlayButton {
				player.add(tracks: [track], .now)
				viewState.navigate(to: [.track(track, isNowPlaying: true)])
			}
			.disabled(!track.isPlayable)
		}
	}
	
	private func favoriteButton(for track: Track) -> some View {
		HeaderFavoriteButton(isFavorite: favoritesState.contains(track: track)) {
			if favoritesState.contains(track: track) {
				Task {
					_ = await favoritesState.removeTrack(trackId: track.id)
				}
			} else {
				Task {
					_ = await favoritesState.addTrack(trackId: track.id)
				}
			}
		}
	}
	
	@ViewBuilder
	private var tabOptions: some View {
		ForEach(TrackInspectorTab.allCases) { tab in
			Text(tab.title)
				.tag(tab)
				// Greyed out for a track without lyrics. Unlike disabled(_:), this reaches a single segment.
				.selectionDisabled(tab == .lyrics && lyricsUnavailable)
		}
	}
	
	private var tabPicker: some View {
		Picker("Track Inspector", selection: tabSelection) {
			tabOptions
		}
		.pickerStyle(.segmented)
		.labelsHidden()
		.controlSize(.small)
		.fixedSize()
	}
	
	private var tabMenuPicker: some View {
		Menu {
			Picker("Track Inspector", selection: tabSelection) {
				tabOptions
			}
			.pickerStyle(.inline)
			.labelsHidden()
		} label: {
			HStack(spacing: 4) {
				Text(selectedTab.title)
					.font(.system(size: 12))
				Image(systemName: "chevron.up.chevron.down")
					.font(.system(size: 9))
			}
			.foregroundStyle(.secondary)
			.lineLimit(1)
			.fixedSize(horizontal: true, vertical: false)
		}
		// The borderless button style draws a native pop-up button, which ignores the label's secondary colour
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize(horizontal: true, vertical: false)
	}
	
	@ViewBuilder
	private func lyricsSection(for track: Track) -> some View {
		if loadingState == .loading {
			HStack {
				Spacer()
				ProgressView()
					.controlSize(.small)
				Spacer()
			}
			.padding(.vertical, 24)
		} else if loadingState == .successful, let lyrics {
			VStack(alignment: .leading, spacing: 8) {
				if lyricsFollowing != nil {
					Text("LIVE")
						.font(.system(size: 10, weight: .bold))
						.foregroundStyle(.white)
						.padding(.horizontal, 6)
						.padding(.vertical, 2)
						.background(.red, in: Capsule())
				}
				
				if let syncedLines {
					let activeLine = lyricsFollowing != nil ? playbackInfo.activeLyricsLine : nil
					VStack(alignment: .leading, spacing: 12) {
						ForEach(syncedLines.indices, id: \.self) { index in
							let line = syncedLines[index]
							let isActive = index == activeLine
							Text(line.text.isEmpty ? " " : line.text)
								.font(.serifHeading(size: 22, weight: isActive ? .semibold : .regular))
								.foregroundStyle(isActive ? .primary : .secondary)
								.frame(maxWidth: .infinity, alignment: .leading)
								.contentShape(.rect)
								.id(index)
								.onTapGesture {
									if isCurrentlyPlayingTrack {
										player.seek(toSeconds: line.time)
									}
								}
						}
					}
				} else {
					Text(lyrics)
						.font(.serifHeading(size: 22, weight: .regular))
						.textSelection(.enabled)
				}
			}
			.contextMenu {
				Button("Copy Lyrics") {
					Pasteboard.copy(string: lyrics)
				}
			}
		} else {
			Text("No Lyrics available")
				.font(.system(size: 13))
				.foregroundStyle(.secondary)
				.padding(.vertical, 8)
		}
	}
	
	private func scrollToActiveLine(using proxy: ScrollViewProxy, animated: Bool) {
		guard lyricsFollowing != nil, let syncedLines else {
			return
		}
		func scroll() {
			if let line = playbackInfo.activeLyricsLine, syncedLines.indices.contains(line) {
				proxy.scrollTo(line, anchor: .center)
			} else {
				// Before the first line, like at the start of a track, the very top
				proxy.scrollTo(Self.lyricsTopID, anchor: .top)
			}
		}
		if animated && !reduceMotion {
			withAnimation(.easeInOut(duration: 0.3)) {
				scroll()
			}
		} else {
			scroll()
		}
	}
	
	@ViewBuilder
	private func infoSection(for track: Track) -> some View {
		// As many columns as fit, so a wide pane shows more of the info side by side
		LazyVGrid(
			columns: [GridItem(.adaptive(minimum: 120), spacing: 16, alignment: .topLeading)],
			alignment: .leading,
			spacing: 12
		) {
			infoItem(label: "Track", value: "\(track.trackNumber)")
			infoItem(label: "Disc", value: "\(track.volumeNumber)")
			infoItem(label: "Duration", value: secondsToHoursMinutesSecondsString(seconds: track.duration))
			infoItem(label: "Quality", value: track.audioQuality?.rawValue ?? "Standard")
			if let format = playingFormat(of: track) {
				Group {
					infoItem(label: "Bit Depth", value: bitDepthString(of: format))
					infoItem(label: "Sample Rate", value: format.sampleRate.map(sampleRateString) ?? "–")
				}
				.help("The format the track plays in")
			}
			if let version = track.version, !version.isEmpty {
				infoItem(label: "Version", value: version)
			}
		}
		.padding(.top, 4)
	}
	
	/// Only known for the track that plays, once its stream is loaded
	private func playingFormat(of track: Track) -> Player.StreamFormat? {
		let format = player.currentStreamFormat
		guard isCurrentlyPlayingTrack, format.trackID == track.id,
			  format.sampleRate != nil || format.bitDepth != nil else {
			return nil
		}
		return format
	}
	
	private func bitDepthString(of format: Player.StreamFormat) -> String {
		if let bitDepth = format.bitDepth {
			return "\(bitDepth)-bit"
		}
		// Lossy formats have no bit depth of their own
		switch format.codec {
		case "AAC", "E-AC-3", "Dolby Atmos":
			return "Lossy (\(format.codec!))"
		default:
			return "–"
		}
	}
	
	private func sampleRateString(_ sampleRate: Double) -> String {
		let kHz = sampleRate / 1000
		return kHz.rounded() == kHz ? "\(Int(kHz)) kHz" : String(format: "%.1f kHz", kHz)
	}
	
	private func infoItem(label: String, value: String) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(label)
				.font(.system(size: 11))
				.foregroundStyle(.secondary)
			Text(value)
				.font(.system(size: 12))
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
	
	private func fetchLyrics(for track: Track) async {
		loadingState = .loading
		lyrics = nil
		syncedLines = nil
		lyricsTrackID = nil
		let response = await track.getLyrics(session: session)
		guard !Task.isCancelled else { return }
		lyrics = response?.lyrics
		syncedLines = response?.syncedLines
		lyricsTrackID = track.id
		loadingState = lyrics == nil ? .error : .successful
	}
}

private struct LyricsFollowing: Equatable {
	let trackID: Int
	let lineTimes: [Double]
}
