//
//  LoginInfo.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

@Observable
final class LoginInfo {
	var showModal = false
	var addingKind: LoginKind?
	var loginKinds: Set<LoginKind> = []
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
	
	var loginSteps: String {
		switch self {
		case .device: "Sign in and confirm the login right here in Tondal."
		case .pkce: "Sign in right here in Tondal — no manual URL copying needed."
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
