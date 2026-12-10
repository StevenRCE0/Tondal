//
//  AppIntent.swift
//  TidalWidget
//

import AppIntents
import WidgetKit

/// The random album widget's settings, under Edit Widget
struct RandomAlbumConfiguration: WidgetConfigurationIntent {
	static let title: LocalizedStringResource = "Random Album"
	static let description = IntentDescription("Suggests an album from your library.")
	
	@Parameter(title: "Suggest Another Album", default: .hour)
	var refresh: RandomAlbumRefresh
}

/// How often the widget suggests another album. 10 minutes is about as often as WidgetKit keeps up with widgets
/// reliably, a day the least often worth offering.
enum RandomAlbumRefresh: Int, AppEnum {
	case tenMinutes = 10
	case thirtyMinutes = 30
	case hour = 60
	case threeHours = 180
	case sixHours = 360
	case twelveHours = 720
	case day = 1440
	
	static let typeDisplayRepresentation: TypeDisplayRepresentation = "Interval"
	
	static let caseDisplayRepresentations: [RandomAlbumRefresh: DisplayRepresentation] = [
		.tenMinutes: "Every 10 Minutes",
		.thirtyMinutes: "Every 30 Minutes",
		.hour: "Every Hour",
		.threeHours: "Every 3 Hours",
		.sixHours: "Every 6 Hours",
		.twelveHours: "Every 12 Hours",
		.day: "Every Day",
	]
	
	var minutes: Int { rawValue }
}
