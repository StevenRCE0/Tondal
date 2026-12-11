//
//  WorkHeaderRow.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct WorkHeaderRow: View {
	let title: String
	let composer: String?
	let tracks: [Track]
	let player: Player
	let play: () -> Void

	var body: some View {
		HStack(alignment: .firstTextBaseline) {
			titleText
				.font(.system(size: 12, weight: .semibold))
				.fixedSize(horizontal: false, vertical: true)
			Spacer(minLength: 5)
			Text("\(tracks.count) movements · \(secondsToHoursMinutesSecondsString(seconds: tracks.reduce(0) { $0 + $1.duration }))")
				.font(.system(size: 11).monospacedDigit())
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.layoutPriority(1)
		}
		.padding(.horizontal)
		.padding(.top, 14)
		.padding(.bottom, ListRow.verticalPadding)
		.accessibilityElement(children: .combine)
		.accessibilityAddTraits(.isHeader)
		.contentShape(.rect)
		.onTapGesture(count: 2, perform: play)
		.accessibilityAction { play() }
		.contextMenu {
			Button("Play Work") {
				player.add(tracks: tracks, .now)
			}
			Button("Play Work Next") {
				player.add(tracks: tracks, .next)
			}
			Button("Add Work to Queue") {
				player.add(tracks: tracks, .last)
			}
		}
	}

	private var titleText: Text {
		guard let composer else {
			return Text(title)
		}
		return Text("\(composer): ").foregroundStyle(.secondary) + Text(title)
	}
}
