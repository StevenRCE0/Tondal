//
//  TitleBadges.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

func titleTextWithBadges(
	_ title: String,
	subtitle: String? = nil,
	badges: Badges,
	badgeFont: Font = .system(size: 11)
) -> Text {
	var text = Text(title)
	if let subtitle, !subtitle.isEmpty {
		text = text + Text(" \(subtitle)").foregroundStyle(.secondary)
	}
	for (index, symbol) in badges.symbols.enumerated() {
		let separator = index == 0 ? " " : "\u{2009}"
		let icon = Text(Image(systemName: symbol))
			.font(badgeFont)
			.foregroundStyle(.secondary)
		text = text + Text(separator) + icon
	}
	return text
}

struct Badges {
	let symbols: [String]
	
	init(for track: Track, isOffline: Bool) {
		self.init(isExplicit: track.explicit, formats: track.audioFormats, isOffline: isOffline)
	}
	
	init(for album: Album, isOffline: Bool) {
		self.init(isExplicit: album.explicit ?? false, formats: Array(album.audioFormats.prefix(1)), isOffline: isOffline)
	}
	
	init(for video: Video, showsVideoIcon: Bool = false, isOffline: Bool) {
		self.init(isVideo: showsVideoIcon, isExplicit: video.explicit, isOffline: isOffline)
	}
	
	init(for playlist: Playlist, isOffline: Bool) {
		self.init(isOffline: isOffline)
	}
	
	private init(isVideo: Bool = false, isExplicit: Bool = false, formats: [AudioFormat] = [], isOffline: Bool) {
		var symbols: [String] = []
		if isVideo { symbols.append("play.rectangle") }
		if isExplicit { symbols.append("e.square") }
		symbols += formats.map(\.systemImage)
		if isOffline { symbols.append("arrow.down.circle.fill") }
		self.symbols = symbols
	}
}
