//
//  TidalWidgetBundle.swift
//  TidalWidget
//
//  Created by 砚渤 on 10/12/2026.
//

import SwiftUI
import WidgetKit

@main
struct TidalWidgetBundle: WidgetBundle {
	var body: some Widget {
		TidalWidget()
		// Controls came with macOS 26, the album widget runs from the app's macOS 15 on
		if #available(macOS 26.0, *) {
			TidalWidgetControl()
			RandomAlbumControl()
		}
	}
}
