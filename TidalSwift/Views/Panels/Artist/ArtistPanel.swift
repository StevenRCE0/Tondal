//
//  ArtistPanel.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct ArtistPanel: View {
	let session: Session
	let player: Player
	let viewState: ViewState
	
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
	@Environment(LibraryState.self) private var library
	@Environment(\.columnID) private var columnID
	
	private var currentView: TidalSwiftView? {
		viewState.view(id: columnID)
	}
	
	private var artist: Artist? { currentView?.artist }
	private var topTracks: [Track] { currentView?.tracks ?? [] }
	private var albums: [Album] { currentView?.albums ?? [] }
	private var epsAndSingles: [Album] { currentView?.albumsEpsAndSingles ?? [] }
	private var appearances: [Album] { currentView?.albumsAppearances ?? [] }
	private var videos: [Video] { currentView?.videos ?? [] }
	
	init(session: Session, player: Player, viewState: ViewState) {
		self.session = session
		self.player = player
		self.viewState = viewState
	}
	
	var body: some View {
		VStack(spacing: 0) {
			if let artist {
				ColumnHeaderBar(
					title: artist.name,
					subtitle: subtitleText
				) {
					ViewThatFits(in: .horizontal) {
						HStack(spacing: Panel.actionSpacing) {
							playButton
							libraryButton(for: artist)
							HeaderShareButton(url: artist.url, title: artist.name)
							tabMenuPicker
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HStack(spacing: Panel.actionSpacing) {
							playButton
							tabMenuPicker
							HeaderMoreMenu {
								libraryButton(for: artist)
								HeaderShareButton(url: artist.url, title: artist.name)
							}
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HeaderMoreMenu {
							playButton
							libraryButton(for: artist)
							HeaderShareButton(url: artist.url, title: artist.name)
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
					VStack(alignment: .leading, spacing: Panel.sectionSpacing) {
						switch selectedTab {
						case .albums, .epsAndSingles, .appearances:
							let shown = selectedTab == .albums ? albums : selectedTab == .epsAndSingles ? epsAndSingles : appearances
							CollectionGrid(rowSpacing: 28, items: .albums(shown)) {
								ForEach(shown) { AlbumGridItem(album: $0, showArtists: false, showReleaseDate: true, session: session, player: player) }
							}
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
							CollectionGrid {
								ForEach(videos) { VideoGridItem(video: $0, showArtist: false, session: session, player: player) }
							}
						case .bio:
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
		HeaderPlayButton(tracks: topTracks, player: player, viewState: viewState)
			.disabled(topTracks.isEmpty)
	}
	
	private func libraryButton(for artist: Artist) -> some View {
		HeaderLibraryButton(isInLibrary: library.contains(artist: artist)) {
			if library.contains(artist: artist) {
				library.remove(artist: artist)
			} else {
				library.add(artist: artist)
			}
		}
	}
	
	private var tabMenuPicker: some View {
		HeaderTabMenu(title: selectedTab.title) {
			Picker("Artist Section", selection: $selectedTab) {
				ForEach(ArtistTab.allCases) { tab in
					Text(tab.title).tag(tab)
				}
			}
			.pickerStyle(.inline)
			.labelsHidden()
		}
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
