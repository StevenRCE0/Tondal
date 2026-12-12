//
//  TidalLinks.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 29.09.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "TidalLinks")

extension URL {
	/// Tidal's sharing page for an item URL, which lets the recipient pick their music service
	var tidalShareUrl: URL {
		appending(path: "u")
	}
}

extension ViewState {
	/// The URL the Share button of the current view copies, if it has one
	var currentShareUrl: URL? {
		switch stack.last?.viewType {
		case .artist:
			stack.last?.artist?.webURL?.tidalShareUrl
		case .album:
			stack.last?.album?.webURL?.tidalShareUrl
		case .playlist:
			stack.last?.playlist?.webURL?.tidalShareUrl
		default:
			nil
		}
	}
	
	/// Opens the view for a link. Tracks open their album, videos play in a window of their own. Only a Tidal account's window opens Tidal's links.
	func open(_ link: TidalLink) {
		Task {
			if await !push(link) {
				logger.error("Couldn't load \(String(describing: link))")
				#if canImport(AppKit)
				NSSound.beep()
				#endif
			}
		}
	}
	
	private func push(_ link: TidalLink) async -> Bool {
		switch link {
		case .track(let id):
			guard let track = try? await service.track(.tidal(.track, id)) else { return false }
			if let album = track.album {
				navigate(to: [.album(album), .track(track)])
			} else {
				navigate(to: [.track(track)])
			}
		case .album(let id):
			guard service.providerID == .tidal else { return false }
			navigate(to: [.album(id: .tidal(.album, id))])
		case .artist(let id):
			guard service.providerID == .tidal else { return false }
			navigate(to: [.artist(id: .tidal(.artist, id))])
		case .playlist(let uuid):
			guard service.providerID == .tidal else { return false }
			navigate(to: [.playlist(id: .tidal(.playlist, uuid))])
		case .video(let id):
			#if canImport(AppKit)
			// There's no view for a single video, so it plays like on a double click
			guard let video = try? await service.video(.tidal(.video, id)) else { return false }
			return await player.play(video: video)
			#else
			return false
			#endif
		}
		return true
	}
}
