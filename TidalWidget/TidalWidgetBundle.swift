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
		if #available(macOS 26.0, *) {
			TidalWidgetControl()
			RandomAlbumControl()
		}
	}
}
