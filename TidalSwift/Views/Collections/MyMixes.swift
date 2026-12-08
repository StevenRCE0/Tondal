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
		VStack(spacing: 0) {
			ColumnHeaderBar(title: "My Mixes")
			
			ScrollView {
				VStack(alignment: .leading) {
					if let mixes = viewState.view(at: columnIndex)?.mixes {
						MixGrid(mixes: mixes, session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}
