//
//  LyricsLines.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct LyricsLines: View {
	let lyrics: String
	let syncedLines: [SyncedLyricsLine]?
	let isLive: Bool
	let activeLine: Int?
	let seek: ((Double) -> Void)?
	
	var body: some View {
		VStack(alignment: .leading, spacing: Panel.itemSpacing) {
			if isLive {
				Text("LIVE")
					.font(.system(size: 10, weight: .bold))
					.foregroundStyle(.white)
					.padding(.horizontal, 6)
					.padding(.vertical, 2)
					.background(.red, in: Capsule())
			}
			
			if let syncedLines {
				VStack(alignment: .leading, spacing: Panel.contentSpacing) {
					ForEach(syncedLines.indices, id: \.self) { index in
						let line = syncedLines[index]
						let isActive = index == activeLine
						Text(line.text.isEmpty ? " " : line.text)
							.font(.serifHeading(size: 22, weight: isActive ? .semibold : .regular))
							.foregroundStyle(isActive ? .primary : .secondary)
							.frame(maxWidth: .infinity, alignment: .leading)
							.contentShape(.rect)
							.id(index)
							.onTapGesture {
								seek?(line.time)
							}
					}
				}
			} else {
				Text(lyrics)
					.font(.serifHeading(size: 22, weight: .regular))
					.textSelection(.enabled)
			}
		}
		.contextMenu {
			Button("Copy Lyrics") {
				Pasteboard.copy(string: lyrics)
			}
		}
	}
}
