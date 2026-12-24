import Foundation

/// What controls the player from outside the app
nonisolated enum ExternalController {
	/// The media keys, Control Center and headphone buttons, through `NowPlaying`
	case system
	/// The Sonos app and the speakers' buttons, through `SonosPlayer`
	case sonos
}

/// What an external controller can ask the player to do
nonisolated enum ExternalCommand: Equatable, Sendable {
	case play
	case pause
	case togglePlay
	case next
	case previous
	case seek(to: Double)
}
