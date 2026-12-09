//
//  MyMixes.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 27.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct MyMixes: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnIndex) private var columnIndex
	
	var body: some View {
		let mixes = viewState.view(at: columnIndex)?.mixes ?? []
		let loadingState = viewState.view(at: columnIndex)?.loadingState
		
		VStack(spacing: 0) {
			ColumnHeaderBar(title: "My Mixes")
			
			// Without mixes, the library can't read the page and reports it as a failure
			if mixes.isEmpty && loadingState != .loading {
				ContentUnavailableView {
					Label("No Mixes Yet", systemImage: "square.stack")
				} description: {
					Text("Mixes made for you appear here as you listen to music.")
				} actions: {
					Button("Refresh") {
						viewState.refreshCurrentView()
					}
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				ScrollView {
					VStack(alignment: .leading) {
						MixGrid(mixes: mixes, session: session, player: player)
						Spacer(minLength: 0)
					}
					.columnContentPadding()
				}
			}
		}
	}
}
