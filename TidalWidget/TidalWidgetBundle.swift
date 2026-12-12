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
