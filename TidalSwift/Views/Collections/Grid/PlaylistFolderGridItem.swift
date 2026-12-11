//
//  PlaylistFolderGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 30.11.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct PlaylistFolderGridItem: View {
	let folder: PlaylistFolder
	
	@Environment(ViewState.self) private var viewState
	@GridItemWidth private var itemSize
	
	var body: some View {
		VStack {
			ZStack {
				Rectangle()
					.fill(.quaternary)
					.frame(width: itemSize, height: itemSize)
					.cornerRadius(Artwork.cornerRadius)
				Image(systemName: "folder.fill")
					.resizable()
					.scaledToFit()
					.frame(width: 70)
					.foregroundStyle(.secondary)
			}
			.accessibilityHidden(true)
			Text(folder.name)
				.lineLimit(1)
				.frame(width: itemSize)
			if let numberOfItems = folder.numberOfItems {
				Text("\(numberOfItems) \(numberOfItems == 1 ? "Item" : "Items")")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
		.padding(Tile.padding)
		.help(folder.name)
		.contentShape(Rectangle())
		.onTapGesture(perform: open)
		.accessibilityElement(children: .combine)
		.accessibilityLabel("Folder \(folder.name)")
		.accessibilityAddTraits(.isButton)
		.accessibilityAction(.default, open)
		.contextMenu {
			PlaylistFolderContextMenu(folder: folder)
		}
	}
	
	private func open() {
		viewState.show(folder: folder)
	}
}
