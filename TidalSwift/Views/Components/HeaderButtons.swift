//
//  HeaderButtons.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

/// Play button of a header bar
struct HeaderPlayButton: View {
	let action: () -> Void
	
	var body: some View {
		Button(action: action) {
			Label("Play", systemImage: "play.fill")
				.font(.system(size: 12, weight: .medium))
				.labelStyle(.headerButton)
		}
		.buttonStyle(.plain)
	}
}

/// Favorite button of a header bar. The view decides what toggling the favorite does.
struct HeaderFavoriteButton: View {
	let isFavorite: Bool
	let action: () -> Void
	
	var body: some View {
		Button(action: action) {
			Label(isFavorite ? "Favorited" : "Favorite", systemImage: isFavorite ? "heart.fill" : "heart")
				.font(.system(size: 12))
				.labelStyle(.headerButton)
		}
		.buttonStyle(.plain)
		.accessibilityLabel("Favorite")
		.accessibilityAddTraits(isFavorite ? .isSelected : [])
	}
}

/// The artists in a header's subtitle. One opens the artist, several open a menu to pick one.
struct HeaderArtistsLink: View {
	let artists: [Artist]
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnIndex) private var columnIndex
	
	var body: some View {
		if artists.count > 1 {
			Menu {
				ForEach(artists) { artist in
					Button(artist.name) {
						open(artist)
					}
				}
			} label: {
				label
			}
			// Drawn by SwiftUI, so the label keeps its colour, like the other header menus
			.menuStyle(.button)
			.buttonStyle(.plain)
			.menuIndicator(.hidden)
			.fixedSize(horizontal: true, vertical: false)
			.help("Show an artist")
		} else {
			Button {
				if let artist = artists.first {
					open(artist)
				}
			} label: {
				label
			}
			.buttonStyle(.plain)
			.disabled(artists.isEmpty)
		}
	}
	
	private var label: some View {
		Text(artists.formArtistString())
			.foregroundStyle(.primary)
	}
	
	private func open(_ artist: Artist) {
		viewState.navigate(
			to: [.artist(id: artist.id, artist: artist)],
			from: columnIndex
		)
	}
}

/// Icon and title closer together than the default label style puts them.
/// Menus, like the header's More menu, draw labels themselves and ignore it.
struct HeaderButtonLabelStyle: LabelStyle {
	func makeBody(configuration: Configuration) -> some View {
		HStack(spacing: 3) {
			configuration.icon
				.imageScale(.small)
			configuration.title
		}
		.lineLimit(1)
		.fixedSize(horizontal: true, vertical: false)
	}
}

extension LabelStyle where Self == HeaderButtonLabelStyle {
	static var headerButton: HeaderButtonLabelStyle { HeaderButtonLabelStyle() }
}
