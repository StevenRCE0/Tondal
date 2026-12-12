import SwiftUI

struct ArtistPanel: View {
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
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.columnID) private var columnID
	
	private var currentView: TidalSwiftView? {
		viewState.view(id: columnID)
	}
	
	private var artist: MediaArtist? { currentView?.artist }
	private var topTracks: [MediaTrack] { currentView?.tracks ?? [] }
	private var albums: [MediaAlbum] { currentView?.albums ?? [] }
	private var epsAndSingles: [MediaAlbum] { currentView?.albumsEpsAndSingles ?? [] }
	private var appearances: [MediaAlbum] { currentView?.albumsAppearances ?? [] }
	private var videos: [MediaVideo] { currentView?.videos ?? [] }
	
	private var tabs: [ArtistTab] {
		ArtistTab.allCases.filter { tab in
			switch tab {
			case .videos: browser.supports(.videos)
			case .bio: browser.supports(.artistBios)
			default: true
			}
		}
	}
	
	private var isOfflineWithoutContent: Bool {
		!NetworkStatus.shared.isConnected
			&& currentView?.loadingState == .error
			&& topTracks.isEmpty && albums.isEmpty && epsAndSingles.isEmpty
			&& appearances.isEmpty && videos.isEmpty
	}
	
	init(player: Player, viewState: ViewState) {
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
							HeaderShareButton(url: artist.webURL, title: artist.name)
							tabMenuPicker
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HStack(spacing: Panel.actionSpacing) {
							playButton
							tabMenuPicker
							HeaderMoreMenu {
								libraryButton(for: artist)
								HeaderShareButton(url: artist.webURL, title: artist.name)
							}
						}
						.fixedSize(horizontal: true, vertical: false)
						
						HeaderMoreMenu {
							playButton
							libraryButton(for: artist)
							HeaderShareButton(url: artist.webURL, title: artist.name)
							Divider()
							Picker("Section", selection: $selectedTab) {
								ForEach(tabs) { tab in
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
			
			if isOfflineWithoutContent {
				PanelUnavailable(
					title: "Artist Unavailable",
					offlineMessage: "Connect to the internet to load this artist."
				)
			} else {
				ScrollView {
					if let artist {
						VStack(alignment: .leading, spacing: Panel.sectionSpacing) {
							switch selectedTab {
							case .albums, .epsAndSingles, .appearances:
								let shown = selectedTab == .albums ? albums : selectedTab == .epsAndSingles ? epsAndSingles : appearances
								CollectionGrid(rowSpacing: 28, items: .albums(shown)) {
									ForEach(shown) { AlbumGridItem(album: $0, showArtists: false, showReleaseDate: true, player: player) }
								}
							case .topTracks:
								TrackList(
									tracks: topTracks,
									showCover: true,
									showAlbumTrackNumber: false,
									showArtist: true,
									showAlbum: true,
									playlist: nil,
									player: player
								)
							case .videos:
								CollectionGrid {
									ForEach(videos) { VideoGridItem(video: $0, showArtist: false, player: player) }
								}
							case .bio:
								ArtistBioView(service: browser.service, artist: artist, embedded: true)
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
		.reloadsWhenOnline()
	}
	
	private var playButton: some View {
		HeaderPlayButton(tracks: topTracks, player: player, viewState: viewState)
			.disabled(topTracks.isEmpty)
	}
	
	@ViewBuilder
	private func libraryButton(for artist: MediaArtist) -> some View {
		if library.isEditable {
			artistLibraryButton(for: artist)
		}
	}
	
	private func artistLibraryButton(for artist: MediaArtist) -> some View {
		HeaderLibraryButton(isInLibrary: library.contains(artist.id)) {
			if library.contains(artist.id) {
				library.remove(artist: artist)
			} else {
				library.add(artist: artist)
			}
		}
	}
	
	private var tabMenuPicker: some View {
		HeaderTabMenu(title: selectedTab.title) {
			Picker("Artist Section", selection: $selectedTab) {
				ForEach(tabs) { tab in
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
