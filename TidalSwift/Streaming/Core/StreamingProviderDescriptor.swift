import Foundation

nonisolated enum StreamingLoginMethod: String, Codable, Sendable {
	/// The user opens a URL on any device and approves a code there, while the app polls, see ``StreamingAuthentication/startDeviceLogin()``
	case deviceCode
	/// The user logs in in a browser, which redirects back to the app, see ``StreamingAuthentication/startWebLogin()``
	case webRedirect
	/// The app shows the login URL as a QR code, which the user scans with the provider's phone app and confirms there, while the app polls.
	/// Runs through ``StreamingAuthentication/startDeviceLogin()``, like ``deviceCode``.
	case qrCode
	/// The provider reads a library on this device, which the user lets the app access. Its login view asks for that access.
	case localAccess
}

/// What the app shows about a provider and what it may ask of it
nonisolated struct StreamingProviderDescriptor: Identifiable, Hashable, Sendable {
	let id: StreamingProviderID
	let displayName: String
    let iconSystemName: String
	let capabilities: StreamingCapabilities
	/// The qualities ``StreamingPlayback/playbackSource(for:quality:preferSpatialAudio:)`` accepts, from worst to best
	let qualities: [AudioQualityTier]
	let loginMethods: [StreamingLoginMethod]
	/// Works only in part so far. The app marks it where the user picks a provider.
	var isExperimental = false
}
