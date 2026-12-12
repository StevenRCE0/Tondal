import AppIntents
import WidgetKit

struct RandomAlbumConfiguration: WidgetConfigurationIntent {
	static let title: LocalizedStringResource = "Random Album"
	static let description = IntentDescription("Suggests an album from your library.")
	
	@Parameter(title: "Account")
	var account: WidgetAccount?
	
	@Parameter(title: "Suggest Another Album", default: .hour)
	var refresh: RandomAlbumRefresh
}

struct WidgetAccount: AppEntity {
	static let typeDisplayRepresentation: TypeDisplayRepresentation = "Account"
	static let defaultQuery = WidgetAccountQuery()
	
	let id: UUID
	let name: String
	
	var displayRepresentation: DisplayRepresentation {
		DisplayRepresentation(title: "\(name)")
	}
	
	init(_ snapshot: WidgetShared.AccountSnapshot) {
		id = snapshot.id
		name = snapshot.name
	}
}

struct WidgetAccountQuery: EntityQuery {
	func entities(for identifiers: [UUID]) async throws -> [WidgetAccount] {
		WidgetShared.accounts.filter { identifiers.contains($0.id) }.map(WidgetAccount.init)
	}
	
	func suggestedEntities() async throws -> [WidgetAccount] {
		WidgetShared.accounts.map(WidgetAccount.init)
	}
}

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
