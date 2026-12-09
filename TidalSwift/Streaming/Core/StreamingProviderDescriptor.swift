import Foundation

nonisolated enum StreamingLoginMethod: String, Codable, Sendable {
	/// The user opens a URL on any device and approves a code there, while the app polls, see ``StreamingAuthentication/startDeviceLogin()``
	case deviceCode
	/// The user logs in in a browser, which redirects back to the app, see ``StreamingAuthentication/startWebLogin()``
	case webRedirect
}

/// What the app shows about a provider and what it may ask of it
nonisolated struct StreamingProviderDescriptor: Identifiable, Hashable, Sendable {
	let id: StreamingProviderID
	let displayName: String
	let capabilities: StreamingCapabilities
	/// The qualities ``StreamingPlayback/playbackSource(for:quality:preferSpatialAudio:)`` accepts, from worst to best
	let qualities: [AudioQualityTier]
	let loginMethods: [StreamingLoginMethod]
}
