//
//  TitleBadges.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

/// Builds a `Text` with an optional secondary subtitle (such as a track version) and inline SF Symbol badges.
func titleTextWithBadges(
	_ title: String,
	subtitle: String? = nil,
	badges: [String],
	badgeFont: Font = .system(size: 11)
) -> Text {
	var text = Text(title)
	if let subtitle, !subtitle.isEmpty {
		text = text + Text(" \(subtitle)").foregroundStyle(.secondary)
	}
	for (index, symbol) in badges.enumerated() {
		let separator = index == 0 ? " " : "\u{2009}"
		let icon = Text(Image(systemName: symbol))
			.font(badgeFont)
			.foregroundStyle(.secondary)
		text = text + Text(separator) + icon
	}
	return text
}

extension Track {
	func badgeSymbols(isOffline: Bool) -> [String] {
		var symbols: [String] = []
		if explicit {
			symbols.append("e.square")
		}
		if hasHiRes {
			symbols.append("r.circle")
		}
		if audioModes?.contains(.sony360RealityAudio) ?? false {
			symbols.append("0.circle")
		}
		if audioModes?.contains(.dolbyAtmos) ?? false {
			symbols.append("d.circle")
		}
		if isOffline {
			symbols.append("arrow.down.circle.fill")
		}
		return symbols
	}
}

extension Album {
	func badgeSymbols(isOffline: Bool) -> [String] {
		var symbols: [String] = []
		if explicit ?? false {
			symbols.append("e.square")
		}
		if hasHiRes {
			symbols.append("r.circle")
		} else if audioModes?.contains(.sony360RealityAudio) ?? false {
			symbols.append("0.circle")
		} else if audioModes?.contains(.dolbyAtmos) ?? false {
			symbols.append("d.circle")
		}
		if isOffline {
			symbols.append("arrow.down.circle.fill")
		}
		return symbols
	}
}

extension Video {
	func badgeSymbols(includeVideoIcon: Bool = false, isOffline: Bool) -> [String] {
		var symbols: [String] = []
		if includeVideoIcon {
			symbols.append("play.rectangle")
		}
		if explicit {
			symbols.append("e.square")
		}
		if isOffline {
			symbols.append("arrow.down.circle.fill")
		}
		return symbols
	}
}
