//
//  MixGrid.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct MixGrid: View {
	let mixes: [MixesItem]
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	
	var body: some View {
		CollectionGrid(navigation: .mixes(mixes, in: viewState, from: columnID)) {
			ForEach(mixes) { mix in
				MixGridItem(mix: mix, session: session, player: player)
			}
		}
	}
}
