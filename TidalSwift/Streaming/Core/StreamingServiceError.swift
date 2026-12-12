import Foundation

nonisolated enum StreamingServiceError: LocalizedError {
	case notLoggedIn
	/// The provider rejected the stored credentials, so the user has to log in again
	case invalidCredentials(description: String?)
	/// The request didn't reach the provider. Stored credentials may still be valid.
	case network(underlying: any Error)
	case unsupported(StreamingCapabilities)
	case loginMethodUnavailable(StreamingLoginMethod)
	/// The provider doesn't know the item, or doesn't let this account access it
	case notFound(MediaID)
	/// The ID belongs to another provider or names another kind of item than the call expects
	case foreignID(MediaID)
	/// The provider answered, but not with what was asked for
	case requestFailed
	/// The provider can be read but not changed, such as a local library another app owns
	case readOnly

	var errorDescription: String? {
		switch self {
		case .notLoggedIn:
			"Not logged in"
		case let .invalidCredentials(description):
			description ?? "The login is no longer valid. Please log in again."
		case let .network(underlying):
			underlying.localizedDescription
		case let .unsupported(capabilities):
			"This service doesn't support \(capabilities)"
		case .loginMethodUnavailable:
			"This service doesn't offer this way to log in"
		case let .notFound(id):
			"Couldn't find \(id)"
		case let .foreignID(id):
			"\(id) can't be used here"
		case .requestFailed:
			"The request failed"
		case .readOnly:
			"This library can't be changed from Tondal"
		}
	}
}

extension Optional {
	nonisolated func orThrow(_ error: @autoclosure () -> StreamingServiceError = .requestFailed) throws -> Wrapped {
		guard let self else {
			throw error()
		}
		return self
	}
}
