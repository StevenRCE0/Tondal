//
//  MenuItems.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct QueueButtons: View {
	let add: (Player.When) -> Void
	
	var body: some View {
		Button("Play") {
			add(.now)
		}
		Group {
			Button("Add Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
				add(.next)
			}
			Button("Add Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
				add(.last)
			}
		}
		.labelStyle(.titleAndIcon)
	}
}

struct GoToArtistButtons: View {
	let artists: [Artist]
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	
	var body: some View {
		if let first = artists.first, first.name != "Various Artists" {
			ForEach(artists) { artist in
				Button("Go to \(artist.name)", systemImage: "music.mic") {
					viewState.navigate(to: [.artist(id: artist.id, artist: artist)], from: columnID)
				}
			}
			.labelStyle(.titleAndIcon)
			Divider()
		}
	}
}

struct ShowImageButton: View {
	let title: String
	let url: URL?
	let windowTitle: String
	
	init(_ title: String, url: URL?, windowTitle: String) {
		self.title = title
		self.url = url
		self.windowTitle = windowTitle
	}
	
	var body: some View {
		#if canImport(AppKit)
		if let url {
			Button(title) {
				ImageWindowController.show(imageUrl: url, title: windowTitle)
			}
		}
		#endif
	}
}

struct CopyURLButton: View {
	let url: URL?
	
	var body: some View {
		if let url {
			Button("Copy URL") {
				Pasteboard.copy(string: url.tidalShareUrl.absoluteString)
			}
		}
	}
}

struct RadioButton: View {
	let player: Player
	let tracks: () async -> [Track]?
	
	var body: some View {
		Button("Radio") {
			Task {
				if let tracks = await tracks() {
					player.add(tracks: tracks, .now)
				}
			}
		}
	}
}

extension RemovalButton {
	static func download(of name: String, action: @escaping () -> Void) -> RemovalButton {
		RemovalButton("Remove Download", confirming: "Remove the Download of “\(name)”?", message: "It’s deleted from this Mac.", action: action)
	}
	
	static func library(_ name: String, action: @escaping () -> Void) -> RemovalButton {
		RemovalButton("Remove from Library", confirming: "Remove “\(name)” from Your Library?", action: action)
	}
}

struct LibraryButtons<Item>: View {
	let adding: [Item]
	let add: (Item) -> Void
	
	var body: some View {
		if !adding.isEmpty {
			Button("Add to Library") {
				adding.forEach(add)
			}
		}
	}
}

struct DownloadButtons<Item>: View {
	let adding: [Item]
	let add: (Item) async -> Void
	
	var body: some View {
		if !adding.isEmpty {
			Divider()
			Button("Download") {
				Task {
					for item in adding {
						await add(item)
					}
				}
			}
		}
	}
}

struct RemovalButtons: View {
	let kind: String
	var removeDownloads: (() async -> Void)? = nil
	var removeFromLibrary: (() -> Void)? = nil
	
	var body: some View {
		if removeDownloads != nil || removeFromLibrary != nil {
			Divider()
			if let removeDownloads {
				RemovalButton(
					"Remove Download",
					confirming: "Remove the Downloads of the Selected \(kind)?",
					message: "They’re deleted from this Mac."
				) {
					Task {
						await removeDownloads()
					}
				}
			}
			if let removeFromLibrary {
				RemovalButton(
					"Remove from Library",
					confirming: "Remove the Selected \(kind) from Your Library?",
					action: removeFromLibrary
				)
			}
		}
	}
}

extension Array {
	func action(_ each: @escaping (Element) -> Void) -> (() -> Void)? {
		isEmpty ? nil : { forEach(each) }
	}
	
	func action(
		_ each: @escaping (Element) async -> Void,
		then: @escaping () -> Void
	) -> (() async -> Void)? {
		isEmpty ? nil : {
			for item in self {
				await each(item)
			}
			then()
		}
	}
}
