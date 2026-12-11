//
//  HeaderArtistsLink.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct HeaderArtistsLink: View {
	enum Placement {
		case header
		case gridItem
		case listRow
	}

	let artists: [Artist]
	var placement = Placement.header
	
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
			.menuStyle(.button)
			.modifier(LinkButtonStyle(placement: placement))
			.menuIndicator(.hidden)
			.fixedSize(horizontal: placement == .header, vertical: false)
			.help("Show an artist")
		} else {
			Button {
				if let artist = artists.first {
					open(artist)
				}
			} label: {
				label
			}
			.modifier(LinkButtonStyle(placement: placement))
			.disabled(artists.isEmpty)
		}
	}
	
	@ViewBuilder
	private var label: some View {
		switch placement {
		case .header, .gridItem:
			Text(artists.formArtistString())
				.foregroundStyle(placement == .gridItem ? .secondary : .primary)
				.lineLimit(1)
				.contentShape(.rect)
		case .listRow:
			Text(artists.formArtistString())
				.multilineTextAlignment(.leading)
				.fixedSize(horizontal: false, vertical: true)
				.contentShape(.rect)
		}
	}
	
	private func open(_ artist: Artist) {
		viewState.navigate(
			to: [.artist(id: artist.id, artist: artist)],
			from: columnID
		)
	}
}

private struct LinkButtonStyle: ViewModifier {
	let placement: HeaderArtistsLink.Placement

	func body(content: Content) -> some View {
		if placement == .gridItem {
			content.buttonStyle(.plain)
		} else {
			content.buttonStyle(.hoverUnderline)
		}
	}
}
