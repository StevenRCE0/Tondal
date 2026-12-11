//
//  TrackPanel.swift
//  TidalSwift
//
//  Created by Antigravity on 08.12.26.
//

import SwiftUI
import TidalSwiftLib

private enum TrackPanelTab: String, CaseIterable, Identifiable {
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

struct TrackPanel: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(QueueInfo.self) private var queueInfo
	@Environment(PlaybackInfo.self) private var playbackInfo
	@Environment(LibraryState.self) private var library
	@Environment(\.columnID) private var columnID
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	
	@AppStorage("TrackInspectorTab") private var chosenTab: TrackPanelTab = .lyrics
	@State private var loadingState: LoadingState = .loading
	@State private var lyrics: String?
	@State private var syncedLines: [SyncedLyricsLine]?
	@State private var lyricsTrackID: Int?
	@State private var lyricsOwner = UUID()
	
	private var track: Track? {
		viewState.view(id: columnID)?.track
	}
	
	private var isCurrentlyPlayingTrack: Bool {
		guard let track else { return false }
		return queueInfo.currentItem == track
	}
	
	private var lyricsUnavailable: Bool {
		guard let track else { return false }
		return lyricsTrackID == track.id && lyrics == nil
	}
	
	private var selectedTab: TrackPanelTab {
		chosenTab == .lyrics && lyricsUnavailable ? .credits : chosenTab
	}
	
	private var tabSelection: Binding<TrackPanelTab> {
		Binding {
			selectedTab
		} set: { tab in
			chosenTab = tab
		}
	}
	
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
					HStack(spacing: Inline.spacing) {
						Text("By")
							.foregroundStyle(.secondary)
						HeaderArtistsLink(artists: track.artists)
						
						Text("included in")
							.foregroundStyle(.secondary)
						
						Button {
							viewState.navigate(
								to: [.album(id: track.album.id, album: track.album)],
								from: columnID
							)
						} label: {
							Text(track.album.title)
								.foregroundStyle(.primary)
						}
						.buttonStyle(.hoverUnderline)
					}
					.font(.system(size: 12))
					.lineLimit(1)
				} trailingContent: {
					HStack(spacing: Panel.actionSpacing) {
						if !isCurrentlyPlayingTrack {
							playButton(for: track)
						}
						addButton(for: track)
						HeaderMoreMenu(showsIcon: false) {
							TrackContextMenu(track: track, session: session, player: player)
						}
						ViewThatFits(in: .horizontal) {
							tabPicker
							tabMenuPicker
						}
					}
				}
				
				if selectedTab == .lyrics {
					ScrollViewReader { proxy in
						ScrollView {
							VStack(spacing: 0) {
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
						.onChange(of: lyricsFollowing, initial: true) { _, _ in
							scrollToActiveLine(using: proxy, animated: false)
						}
					}
				} else {
					ScrollView {
						tabContent {
							if selectedTab == .credits {
								CreditsView(session: session, track: track)
							} else {
								TrackInfoGrid(track: track, playingFormat: playingFormat(of: track))
							}
						}
					}
				}
			}
			.onChange(of: lyricsFollowing, initial: true) { _, following in
				if let following {
					player.followLyrics(ofTrack: following.trackID, lineTimes: following.lineTimes, owner: lyricsOwner)
				} else {
					player.stopFollowingLyrics(owner: lyricsOwner)
				}
			}
			.loadingTask(id: track.id) {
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
		VStack(alignment: .leading, spacing: Panel.sectionSpacing) {
			content()
			Spacer(minLength: 0)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.columnContentPadding()
	}
	
	private func playButton(for track: Track) -> some View {
		HeaderPlayButton {
			player.add(tracks: [track], .now)
			viewState.navigate(to: [.track(track, isNowPlaying: true)])
		}
		.disabled(!track.isPlayable)
	}
	
	private func addButton(for track: Track) -> some View {
		AddToLibraryButton(isInLibrary: library.contains(track: track)) {
			library.add(track: track)
		}
		.font(.system(size: 12))
	}
	
	@ViewBuilder
	private var tabOptions: some View {
		ForEach(TrackPanelTab.allCases) { tab in
			Text(tab.title)
				.tag(tab)
				.selectionDisabled(tab == .lyrics && lyricsUnavailable)
		}
	}
	
	private var tabPicker: some View {
		Picker("Track Inspector", selection: tabSelection) {
			tabOptions
		}
        .pickerStyle(.segmented)
        .tint(.secondary)
		.labelsHidden()
		.controlSize(.small)
		.fixedSize()
	}
	
	private var tabMenuPicker: some View {
		HeaderTabMenu(title: selectedTab.title) {
			Picker("Track Inspector", selection: tabSelection) {
				tabOptions
			}
			.pickerStyle(.inline)
			.labelsHidden()
		}
	}
	
	@ViewBuilder
	private func lyricsSection(for track: Track) -> some View {
		if loadingState == .loading {
			EmptyView()
		} else if loadingState == .successful, let lyrics {
			LyricsLines(
				lyrics: lyrics,
				syncedLines: syncedLines,
				isLive: lyricsFollowing != nil,
				activeLine: lyricsFollowing != nil ? playbackInfo.activeLyricsLine : nil,
				seek: isCurrentlyPlayingTrack ? { player.seek(toSeconds: $0) } : nil
			)
		} else {
			Text("No Lyrics available")
				.font(.system(size: 13))
				.foregroundStyle(.secondary)
				.padding(.vertical, Panel.itemSpacing)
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
				proxy.scrollTo(Self.lyricsTopID, anchor: .top)
			}
		}
		if animated && !reduceMotion {
			withAnimation(Panel.scrollAnimation) {
				scroll()
			}
		} else {
			scroll()
		}
	}
	
	private func playingFormat(of track: Track) -> Player.StreamFormat? {
		let format = player.currentStreamFormat
		guard isCurrentlyPlayingTrack, format.trackID == track.id,
			  format.sampleRate != nil || format.bitDepth != nil else {
			return nil
		}
		return format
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
