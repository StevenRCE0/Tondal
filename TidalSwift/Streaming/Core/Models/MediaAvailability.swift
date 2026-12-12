import Foundation

/// Whether the logged-in account can stream an item, and if not, why
nonisolated enum MediaAvailability: String, Hashable, Codable, Sendable {
	case available
	/// Only an excerpt streams, usually because the full item needs a better subscription. ``PlaybackSource/isPreview`` marks such a stream.
	case previewOnly
	/// Needs a better subscription than the account has
	case requiresSubscription
	/// Has to be bought before it streams
	case requiresPurchase
	/// Doesn't stream at all, e.g. as it's not licensed in the account's region, not released yet or only in a format the app can't play
	case unavailable

	/// Whether playing it gives anything, if only a preview
	var isPlayable: Bool {
		switch self {
		case .available, .previewOnly: true
		case .requiresSubscription, .requiresPurchase, .unavailable: false
		}
	}
}
