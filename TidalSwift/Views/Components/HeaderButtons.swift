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

/// Add button of a header bar, which adds the item to the favorites. The view decides what toggling does.
///
/// Once added, it's gone, as removing is in the context menu,
/// unless `allowsRemoving` shows a remove button in its place.
struct HeaderFavoriteButton: View {
	let isFavorite: Bool
	var allowsRemoving = false
	let action: () -> Void
	
	var body: some View {
		if !isFavorite {
			Button(action: action) {
				Label("Add", systemImage: "plus")
					.font(.system(size: 12))
					.labelStyle(.headerButton)
			}
			.buttonStyle(.plain)
			.help("Add to Library")
		} else if allowsRemoving {
			Button(action: action) {
				Image(systemName: "minus.circle")
					.font(.system(size: 12))
			}
			.buttonStyle(.plain)
			.help("Remove from Library")
			.accessibilityLabel("Remove from Library")
		}
	}
}

/// The artists in a header's subtitle or under a grid item. One opens the artist, several open a menu to pick one.
struct HeaderArtistsLink: View {
	let artists: [Artist]
	/// Under a grid item: in the secondary colour, and truncated to the item's width instead of keeping its full width
	var isInGridItem = false
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	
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
			.fixedSize(horizontal: !isInGridItem, vertical: false)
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
			.foregroundStyle(isInGridItem ? .secondary : .primary)
			.lineLimit(1)
			.contentShape(.rect)
	}
	
	private func open(_ artist: Artist) {
		viewState.navigate(
			to: [.artist(id: artist.id, artist: artist)],
			from: columnID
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
