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
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	/// Set inside a grid, which grows its items to fill the width
	@Environment(\.gridItemSize) private var gridFillSize
	
	private var itemSize: CGFloat {
		gridFillSize ?? CGFloat(gridItemSize)
	}
	
	var body: some View {
		VStack {
			ZStack {
				Rectangle()
					.fill(.quaternary)
					.frame(width: itemSize, height: itemSize)
					.cornerRadius(CORNERRADIUS)
					.shadow(radius: SHADOWRADIUS, y: SHADOWY)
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
		.padding(5)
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
