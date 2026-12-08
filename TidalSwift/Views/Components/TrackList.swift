//
//  TrackList.swift
//  SwiftUI Player
//
//  Created by Melvin Gundlach on 02.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "TrackList")

/// Tracks, or the tracks and videos of a playlist. Videos open in a window of their own and aren't added to the queue.
struct TrackList: View {
	let items: [PlaylistItem]
	/// The tracks of the items, which are played
	private let tracks: [Track]
	let showCover: Bool
	let showAlbumTrackNumber: Bool
	let showArtist: Bool
	let showAlbum: Bool
	let playlist: Playlist? // Has to be nil if not displaying User Playlist
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(QueueInfo.self) private var queueInfo
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(\.columnIndex) private var columnIndex
	@State private var listWidth: CGFloat = 700
	
	init(tracks: [Track], showCover: Bool, showAlbumTrackNumber: Bool, showArtist: Bool, showAlbum: Bool, playlist: Playlist?, session: Session, player: Player) {
		self.init(
			items: tracks.map(PlaylistItem.track), showCover: showCover, showAlbumTrackNumber: showAlbumTrackNumber,
			showArtist: showArtist, showAlbum: showAlbum, playlist: playlist, session: session, player: player
		)
	}
	
	init(items: [PlaylistItem], showCover: Bool, showAlbumTrackNumber: Bool, showArtist: Bool, showAlbum: Bool, playlist: Playlist?, session: Session, player: Player) {
		self.items = items
		self.tracks = items.compactMap(\.track)
		self.showCover = showCover
		self.showAlbumTrackNumber = showAlbumTrackNumber
		self.showArtist = showArtist
		self.showAlbum = showAlbum
		self.playlist = playlist
		self.session = session
		self.player = player
	}
	
	var body: some View {
		let inspectedTrackIds = Set(viewState.stack.compactMap { $0.viewType == .track ? $0.track?.id : nil })
		let currentTrackId: Int? = !queueInfo.queue.isEmpty ? queueInfo.queue[queueInfo.currentIndex].id : nil
		LazyVStack(spacing: 0) {
			ForEach(items.indices, id: \.self) { index in
				let item = items[index]
				Group {
					switch item {
					case .track(let track):
						let isInspected = inspectedTrackIds.contains(track.id)
						TrackRow(
							track: track,
							showCover: showCover,
							showArtist: showArtist,
							showAlbum: showAlbum,
							trackNumber: showAlbumTrackNumber ? nil : index,
							rowWidth: listWidth,
							isCurrentTrack: currentTrackId == track.id,
							isOffline: offline.isTrackOffline(track: track),
							isFavorite: favoritesState.contains(track: track),
							session: session
						)
						.padding()
						.background {
							if isInspected {
								Rectangle()
									.fill(Color.primary.opacity(0.07))
							}
						}
						.contentShape(.rect)
						.onTapGesture(count: 2) {
							play(track, at: index)
							viewState.navigate(to: [.track(track, isNowPlaying: true)], from: columnIndex)
						}
						.onTapGesture(count: 1) {
							viewState.navigate(to: [.track(track, isNowPlaying: false)], from: columnIndex)
						}
						.accessibilityAction {
							play(track, at: index)
						}
						.contextMenu {
							TrackContextMenu(track: track, indexInPlaylist: playlist != nil ? index : nil, playlist: playlist, session: session, player: player)
						}
					case .video(let video):
						VideoRow(video: video, showArtist: showArtist, showAlbum: showAlbum, rowWidth: listWidth, session: session)
						.padding(.vertical, 5)
						.contentShape(.rect)
						.onTapGesture(count: 2) {
							play(video)
						}
						.accessibilityAction {
							play(video)
						}
						.contextMenu {
							VideoContextMenu(video: video, indexInPlaylist: playlist != nil ? index : nil, playlist: playlist, session: session, player: player)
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
	}
	
	/// - Parameter index: The position among the items, videos included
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

/// Column widths, as fractions of the row
private struct ColumnWidths {
	let title: CGFloat
	let artist: CGFloat
	let album: CGFloat
	
	init(showArtist: Bool, showAlbum: Bool) {
		if showArtist && showAlbum { // Both
			(title, artist, album) = (0.28, 0.28, 0.28)
		} else if showArtist != showAlbum { // One
			(title, artist, album) = (0.40, 0.40, 0.40)
		} else { // None
			(title, artist, album) = (0.66, 0.0, 0.0)
		}
	}
}

/// A video among the tracks of a playlist
private struct VideoRow: View {
	let video: Video
	let showArtist: Bool
	let showAlbum: Bool
	let rowWidth: CGFloat
	let session: Session
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	
	private var widths: ColumnWidths {
		ColumnWidths(showArtist: showArtist, showAlbum: showAlbum)
	}
	
	var body: some View {
		HStack {
			HStack {
				HStack {
					if let imageUrl = video.imageUrl(session: session, resolution: 160) {
						AsyncImage(url: imageUrl, maxPixelSize: 80)
						.aspectRatio(contentMode: .fill)
						.frame(width: 30, height: 30)
						.clipped()
						.cornerRadius(CORNERRADIUS)
						.accessibilityHidden(true)
					} else {
						Rectangle()
							.fill(.black)
							.frame(width: 30, height: 30)
							.cornerRadius(CORNERRADIUS)
					}
					HStack(spacing: 4) {
						Text(video.title)
						Image(systemName: "play.rectangle")
							.secondaryIconColor()
							.accessibilityLabel("Video")
							.help("Video")
							.layoutPriority(1)
						if video.explicit {
							Text("􀂝")
								.foregroundStyle(.secondary)
								.layoutPriority(1)
						}
					}
					Spacer(minLength: 5)
				}
				.frame(width: rowWidth * widths.title)
				.help("\(video.title) – \(video.artists.formArtistString())")
				if showArtist {
					HStack {
						Text(video.artists.formArtistString())
						Spacer(minLength: 5)
					}
					.frame(width: rowWidth * widths.artist)
					.help(video.artists.formArtistString())
				}
				if showAlbum {
					Spacer(minLength: 0)
						.frame(width: rowWidth * widths.album)
				}
			}
			Group {
				Text(secondsToHoursMinutesSecondsString(seconds: video.duration))
				Spacer()
				if offline.isVideoOffline(video: video) {
					Image(systemName: "arrow.down.circle.fill")
						.secondaryIconColor()
				}
				Button {
					Task {
						if favoritesState.contains(video: video) {
							logger.debug("Remove video from Favorites")
							if await favoritesState.removeVideo(videoId: video.id) {
								viewState.refreshCurrentView()
							}
						} else {
							logger.debug("Add video to Favorites")
							await favoritesState.addVideo(videoId: video.id)
						}
					}
				} label: {
					Image(systemName: favoritesState.contains(video: video) ? "heart.fill" : "heart")
						.accessibilityLabel("Favorite")
						.accessibilityAddTraits(favoritesState.contains(video: video) ? .isSelected : [])
				}
				.buttonStyle(.plain)
			}
		}
		.foregroundStyle(video.streamReady ? .primary : .secondary)
		.lineLimit(1)
		.frame(height: 30)
	}
}

private struct TrackRow: View {
	let track: Track
	let showCover: Bool
	let showArtist: Bool
	let showAlbum: Bool
	let trackNumber: Int?
	let rowWidth: CGFloat
	let isCurrentTrack: Bool
	let isOffline: Bool
	let isFavorite: Bool
	let session: Session
	
	private let widths: ColumnWidths
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	
	init(track: Track, showCover: Bool = false, showArtist: Bool, showAlbum: Bool,
		 trackNumber: Int? = nil, rowWidth: CGFloat, isCurrentTrack: Bool,
		 isOffline: Bool, isFavorite: Bool, session: Session) {
		self.track = track
		self.showCover = showCover
		self.showArtist = showArtist
		self.showAlbum = showAlbum
		if let trackNumber = trackNumber {
			self.trackNumber = trackNumber + 1 // To start counting from 1
		} else {
			self.trackNumber = nil
		}
		self.rowWidth = rowWidth
		self.isCurrentTrack = isCurrentTrack
		self.isOffline = isOffline
		self.isFavorite = isFavorite
		self.session = session
		self.widths = ColumnWidths(showArtist: showArtist, showAlbum: showAlbum)
	}
	
	var body: some View {
		HStack {
			HStack {
				HStack(spacing: 10) {
					if showCover {
						ZStack {
							if let coverUrl = track.getCoverUrl(session: session, resolution: 80) {
								AsyncImage(url: coverUrl, maxPixelSize: 80)
								.frame(width: 30, height: 30)
								.cornerRadius(CORNERRADIUS)
								.accessibilityHidden(true)
							} else {
								Rectangle()
									.fill(Color.primary.opacity(0.08))
									.frame(width: 30, height: 30)
									.cornerRadius(CORNERRADIUS)
							}
							if isCurrentTrack {
								Color.black.opacity(0.45)
									.frame(width: 30, height: 30)
									.cornerRadius(CORNERRADIUS)
								Image(systemName: "speaker.wave.2.fill")
									.font(.system(size: 11))
									.foregroundStyle(.white)
							}
						}
					} else if isCurrentTrack {
						Image(systemName: "speaker.wave.2.fill")
							.font(.system(size: 11))
							.foregroundStyle(.primary)
							.frame(width: 20, height: 20)
					} else {
						Text("\(trackNumber ?? track.trackNumber)")
                            .font(
                                .system(size: 10, weight: .medium).monospaced()
                            )
							.foregroundStyle(.secondary)
							.frame(width: 16, height: 16)
							.overlay(
								RoundedRectangle(cornerRadius: 2)
                                    .stroke(.secondary, lineWidth: 1)
							)
					}
					HStack(spacing: 4) {
						// Long titles wrap, with the version flowing on after the title
						titleText
                            .lineLimit(nil)
							.fixedSize(horizontal: false, vertical: true)
                            .lineSpacing(0.8)
						if track.hasAttributes {
							track.attributeHStack
								.layoutPriority(1)
						}
					}
					Spacer(minLength: 5)
				}
				.frame(width: rowWidth * widths.title)
				if showArtist {
					HStack {
						Text(track.artists.formArtistString())
						Spacer(minLength: 5)
					}
					.frame(width: rowWidth * widths.artist)
				}
				if showAlbum {
					HStack {
						Text(track.album.title)
						Spacer(minLength: 5)
					}
					.frame(width: rowWidth * widths.album)
				}
			}
			Group {
				Text(secondsToHoursMinutesSecondsString(seconds: track.duration))
					.font(.system(size: 12).monospacedDigit())
					.foregroundStyle(.secondary)
				Spacer()
				if isOffline {
					Image(systemName: "arrow.down.circle.fill")
						.secondaryIconColor()
				}
				Button {
					if isFavorite {
						logger.debug("Remove from Favorites")
						Task {
							if await favoritesState.removeTrack(trackId: track.id) {
								offline.asyncSyncFavoriteTracks()
								viewState.refreshCurrentView()
							}
						}
					} else {
						logger.debug("Add to Favorites")
						Task {
							if await favoritesState.addTrack(trackId: track.id) {
								offline.asyncSyncFavoriteTracks()
								viewState.refreshCurrentView()
							}
						}
					}
				} label: {
					Image(systemName: isFavorite ? "heart.fill" : "heart")
						.accessibilityLabel("Favorite")
						.accessibilityAddTraits(isFavorite ? .isSelected : [])
				}
				.buttonStyle(.plain)
			}
		}
		.foregroundStyle(track.isPlayable ? .primary : .secondary)
		.lineLimit(1)
		.frame(minHeight: showCover ? 32 : 24)
	}
	
	private var titleText: Text {
		guard let version = track.version, !version.isEmpty else {
			return Text(track.title)
		}
		return Text(track.title) + Text(" \(version)").foregroundStyle(.secondary)
	}
}
