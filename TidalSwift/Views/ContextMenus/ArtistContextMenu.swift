//
//  ArtistContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "ArtistContextMenu")

struct ArtistContextMenu: View {
	let artist: Artist
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(\.collectionSelection) private var selection
	
	var body: some View {
		// When it's one of several selected, the menu acts on all of them
		if let batch = selection?.batch(of: Artist.self, including: artist.collectionKey) {
			ArtistBatchMenu(artists: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		Group {
			Button {
				player.add(artist: artist, .now)
			} label: {
				Label("Play", systemImage: "play")
                    .labelStyle(.titleOnly)
			}
			Button {
				player.add(artist: artist, .next)
			} label: {
				Label("Add Next", systemImage: "text.line.first.and.arrowtriangle.forward")
					.labelStyle(.titleAndIcon)
			}
			Button {
				player.add(artist: artist, .last)
			} label: {
				Label("Add Last", systemImage: "text.line.last.and.arrowtriangle.forward")
					.labelStyle(.titleAndIcon)
			}
			Divider()
			if !favoritesState.contains(artist: artist) {
				Button {
					logger.debug("Add to Favorites")
					favoritesState.add(artist: artist)
				} label: {
					Text("Add to Library")
				}
				Divider()
			}
			Button {
				Task {
					logger.debug("Download all Albums of \(artist.name)")
					guard let albums = await session.artistAlbums(artistId: artist.id) else { return }
					for album in albums where !offline.isAlbumOffline(album: album) {
						await offline.add(album: album)
					}
				}
			} label: {
				Text("Download all Albums")
			}
			Divider()
			Group {
				Button {
					Task {
						logger.debug("Radio")
						if let radioTracks = await artist.radio(session: session) {
							player.add(tracks: radioTracks, .now)
						}
					}
				} label: {
					Text("Radio")
				}
				#if canImport(AppKit)
				if let pictureUrl = artist.pictureUrl(session: session, resolution: 750) {
					Button {
						logger.debug("Picture")
						let controller = ImageWindowController(
							imageUrl: pictureUrl,
							title: artist.name
						)
						controller.window?.title = artist.name
						controller.showWindow(nil)
					} label: {
						Text("Picture")
					}
				}
				Button {
					logger.debug("Bio")
					let controller = ResizableWindowControllerFactory.create(rootView:
						ArtistBioView(session: session, artist: artist)
							.environment(viewState)
					)
					controller.window?.title = "Bio – \(artist.name)"
					controller.showWindow(nil)
				} label: {
					Text("Bio")
				}
				#endif
				if let url = artist.url {
					Button {
						logger.debug("Share Artist")
						Pasteboard.copy(string: url.tidalShareUrl.absoluteString)
					} label: {
						Text("Copy URL")
					}
				}
			}
			// Removing comes last, in a section of its own
			if favoritesState.contains(artist: artist) {
				Divider()
				RemovalButton("Remove from Library", systemImage: "trash", confirming: "Remove “\(artist.name)” from Your Library?") {
					logger.debug("Remove from Favorites")
					favoritesState.remove(artist: artist)
				}
			}
		}
	}
}
