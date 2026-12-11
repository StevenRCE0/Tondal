//
//  HeaderButtons.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct HeaderPlayButton: View {
	let action: () -> Void
	
	var body: some View {
		Button(action: action) {
			Label("Play", systemImage: "play.fill")
				.font(.system(size: 12, weight: .medium))
				.labelStyle(.headerButton)
		}
		.buttonStyle(.plain)
	}
}

struct HeaderLibraryButton: View {
	let isInLibrary: Bool
	var allowsRemoving = false
	let action: () -> Void
	
	var body: some View {
		if !isInLibrary {
			Button(action: action) {
				Label("Add", systemImage: "plus")
					.font(.system(size: 12))
					.labelStyle(.headerButton)
			}
			.buttonStyle(.plain)
			.help("Add to Library")
		} else if allowsRemoving {
			Button(action: action) {
				Image(systemName: "minus.circle")
					.font(.system(size: 12))
			}
			.buttonStyle(.plain)
			.help("Remove from Library")
			.accessibilityLabel("Remove from Library")
		}
	}
}

struct HeaderButtonLabelStyle: LabelStyle {
	func makeBody(configuration: Configuration) -> some View {
		HStack(spacing: 3) {
			configuration.icon
				.imageScale(.small)
			configuration.title
		}
		.lineLimit(1)
		.fixedSize(horizontal: true, vertical: false)
	}
}

extension LabelStyle where Self == HeaderButtonLabelStyle {
	static var headerButton: HeaderButtonLabelStyle { HeaderButtonLabelStyle() }
}

struct AddToLibraryButton: View {
	let isInLibrary: Bool
	let action: () -> Void
	
	var body: some View {
		if !isInLibrary {
			Button(action: action) {
				Image(systemName: "plus")
			}
			.buttonStyle(.plain)
			.help("Add to Library")
			.accessibilityLabel("Add to Library")
		}
	}
}

extension HeaderPlayButton {
	init(tracks: [Track], player: Player, viewState: ViewState) {
		self.init {
			player.add(tracks: tracks, .now, playAt: 0)
			if let firstTrack = tracks.first {
				viewState.navigate(to: [.track(firstTrack, isNowPlaying: true)])
			}
		}
	}
}

struct HeaderActions<Primary: View, More: View>: View {
	@ViewBuilder let primary: () -> Primary
	@ViewBuilder let more: () -> More
	
	var body: some View {
		ViewThatFits(in: .horizontal) {
			HStack(spacing: Panel.actionSpacing) {
				primary()
				more()
			}
			.fixedSize(horizontal: true, vertical: false)
			
			HStack(spacing: Panel.actionSpacing) {
				primary()
				HeaderMoreMenu {
					more()
				}
			}
			.fixedSize(horizontal: true, vertical: false)
			
			HeaderMoreMenu {
				primary()
				more()
			}
		}
	}
}

struct HeaderShareButton: View {
	let url: URL?
	let title: String
	
	var body: some View {
		if let url {
			ShareLink(item: url.tidalShareUrl, preview: SharePreview(title)) {
				HeaderTextLabel("Share")
			}
			.buttonStyle(.plain)
		}
	}
}

struct HeaderDownloadButton: View {
	let isOffline: Bool
	let isDownloading: Bool
	let action: () -> Void
	
	var body: some View {
		if isDownloading && !isOffline {
			HeaderTextLabel("Downloading…")
		} else {
			Button(action: action) {
				HeaderTextLabel(isOffline ? "Downloaded" : "Download")
					.accessibilityLabel("Available Offline")
					.accessibilityAddTraits(isOffline ? .isSelected : [])
			}
			.buttonStyle(.plain)
			.help(isOffline ? "Remove Download" : "Download")
		}
	}
}

struct HeaderTabMenu<Options: View>: View {
	let title: String
	@ViewBuilder let options: () -> Options
	
	var body: some View {
		Menu {
			options()
		} label: {
			HStack(spacing: Inline.spacing) {
				Text(title)
					.font(.system(size: 12))
				Image(systemName: "chevron.up.chevron.down")
					.font(.system(size: 9))
			}
			.foregroundStyle(.secondary)
			.lineLimit(1)
			.fixedSize(horizontal: true, vertical: false)
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize(horizontal: true, vertical: false)
	}
}

private struct HeaderTextLabel: View {
	let text: String
	
	init(_ text: String) {
		self.text = text
	}
	
	var body: some View {
		Text(text)
			.font(.system(size: 12))
			.foregroundStyle(.secondary)
			.lineLimit(1)
			.fixedSize(horizontal: true, vertical: false)
	}
}
