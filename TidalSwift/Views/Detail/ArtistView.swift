//
//  ArtistView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "ArtistView")

struct ArtistView: View {
	let session: Session
	let player: Player
	let viewState: ViewState
	private let explicitColumnIndex: Int?
	
	private enum ArtistTab: String, CaseIterable, Identifiable {
		case albums
		case epsAndSingles
		case appearances
		case topTracks
		case videos
		case bio
		
		var id: Self { self }
		
		var title: String {
			switch self {
			case .albums: return "Albums"
			case .epsAndSingles: return "EPs"
			case .appearances: return "Appearances"
			case .topTracks: return "Top Tracks"
			case .videos: return "Videos"
			case .bio: return "Bio"
			}
		}
	}
	
	@State private var selectedTab: ArtistTab = .albums
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(\.columnIndex) private var envColumnIndex
	
	private var currentView: TidalSwiftView? {
		viewState.view(at: explicitColumnIndex ?? envColumnIndex)
	}
	
	private var artist: Artist? { currentView?.artist }
	private var topTracks: [Track] { currentView?.tracks ?? [] }
	private var albums: [Album] { currentView?.albums ?? [] }
	private var epsAndSingles: [Album] { currentView?.albumsEpsAndSingles ?? [] }
	private var appearances: [Album] { currentView?.albumsAppearances ?? [] }
	private var videos: [Video] { currentView?.videos ?? [] }
	
	init(session: Session, player: Player, viewState: ViewState, columnIndex: Int? = nil) {
		self.session = session
		self.player = player
		self.viewState = viewState
		self.explicitColumnIndex = columnIndex
	}
	
	var body: some View {
		VStack(spacing: 0) {
			if let artist {
				ColumnHeaderBar(
					title: artist.name,
					subtitle: subtitleText
				) {
					ViewThatFits(in: .horizontal) {
						HStack(spacing: 12) {
							playButton
							favoriteButton(for: artist)
							shareButton(for: artist)
							tabMenuPicker
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HStack(spacing: 12) {
							playButton
							tabMenuPicker
							HeaderMoreMenu {
								favoriteButton(for: artist)
								shareButton(for: artist)
							}
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HeaderMoreMenu {
							playButton
							favoriteButton(for: artist)
							shareButton(for: artist)
							Divider()
							Picker("Section", selection: $selectedTab) {
								ForEach(ArtistTab.allCases) { tab in
									Text(tab.title).tag(tab)
								}
							}
							.pickerStyle(.inline)
						}
					}
				}
			} else {
				ColumnHeaderBar(title: "Artist")
			}
			
			ScrollView {
				if let artist {
					VStack(alignment: .leading, spacing: 16) {
						switch selectedTab {
						case .albums:
							AlbumGrid(albums: albums, showArtists: false, showReleaseDate: true, session: session, player: player)
						case .epsAndSingles:
							AlbumGrid(albums: epsAndSingles, showArtists: false, showReleaseDate: true, session: session, player: player)
						case .appearances:
							AlbumGrid(albums: appearances, showArtists: false, showReleaseDate: true, session: session, player: player)
						case .topTracks:
							TrackList(
								tracks: topTracks,
								showCover: true,
								showAlbumTrackNumber: false,
								showArtist: true,
								showAlbum: true,
								playlist: nil,
								session: session,
								player: player
							)
						case .videos:
							VideoGrid(videos: videos, showArtists: false, session: session, player: player)
						case .bio:
							// Embedded, so it has no scroll view, title or padding of its own
							ArtistBioView(session: session, artist: artist, embedded: true)
						}
						Spacer(minLength: 0)
					}
					.columnContentPadding()
				} else {
					Text("Couldn't load Artist")
						.foregroundStyle(.secondary)
						.columnContentPadding()
				}
			}
		}
	}
	
	private var playButton: some View {
		HeaderPlayButton {
			player.add(tracks: topTracks, .now, playAt: 0)
			if let firstTrack = topTracks.first {
				viewState.navigate(to: [.track(firstTrack, isNowPlaying: true)])
			}
		}
		.disabled(topTracks.isEmpty)
	}
	
	private func favoriteButton(for artist: Artist) -> some View {
		HeaderFavoriteButton(isFavorite: favoritesState.contains(artist: artist)) {
			if favoritesState.contains(artist: artist) {
				Task {
					logger.debug("Remove from Favorites")
					if await favoritesState.removeArtist(artistId: artist.id) {
						viewState.refreshCurrentView()
					}
				}
			} else {
				Task {
					logger.debug("Add to Favorites")
					if await favoritesState.addArtist(artistId: artist.id) {
						viewState.refreshCurrentView()
					}
				}
			}
		}
	}
	
	@ViewBuilder
	private func shareButton(for artist: Artist) -> some View {
		if let url = artist.url {
			ShareLink(item: url.tidalShareUrl, preview: SharePreview(artist.name)) {
				Text("Share")
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.fixedSize(horizontal: true, vertical: false)
			}
			.buttonStyle(.plain)
		}
	}
	
	private var tabMenuPicker: some View {
		Menu {
			Picker("Artist Section", selection: $selectedTab) {
				ForEach(ArtistTab.allCases) { tab in
					Text(tab.title).tag(tab)
				}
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
	
	private var subtitleText: String? {
		switch selectedTab {
		case .albums: "\(albums.count) \(albums.count == 1 ? "Album" : "Albums")"
		case .epsAndSingles: "\(epsAndSingles.count) \(epsAndSingles.count == 1 ? "Release" : "Releases")"
		case .appearances: "\(appearances.count) \(appearances.count == 1 ? "Appearance" : "Appearances")"
		case .topTracks: "\(topTracks.count) \(topTracks.count == 1 ? "Track" : "Tracks")"
		case .videos: "\(videos.count) \(videos.count == 1 ? "Video" : "Videos")"
		case .bio: "Biography"
		}
	}
}
