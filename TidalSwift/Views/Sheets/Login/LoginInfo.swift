import SwiftUI
import TidalSwiftLib

@Observable
final class LoginInfo {
	var loginKinds: Set<LoginKind> = []
	/// Until the stored logins are read, when `loginKinds` doesn't tell yet
	var isRestoring = true
}

extension LoginKind {
	var name: String {
		switch self {
		case .device: "Dolby Atmos"
		case .pkce: "Hi-Res"
		}
	}
	
	var advantages: [String] {
		switch self {
		case .device: ["High: FLAC 16 bit / 44.1 kHz", "Dolby Atmos"]
		case .pkce: ["All qualities: Low, High and Max (FLAC up to 24 bit / 192 kHz)"]
		}
	}
	
	var limitations: [String] {
		switch self {
		case .device: ["No Hi-Res", "No Low qualities, plays High instead"]
		case .pkce: ["No Dolby Atmos, tracks play in stereo"]
		}
	}
	
	var other: LoginKind {
		self == .device ? .pkce : .device
	}
}

func loginMessage(for error: Error) -> String {
	switch error as? SessionError {
	case .differentAccount:
		"This is another Tidal account than the one you're logged in with."
	case .invalidCredentials(let description):
		description ?? "Tidal rejected the login."
	case .network:
		"Couldn't reach Tidal. Check your internet connection."
	default:
		error.localizedDescription
	}
}
