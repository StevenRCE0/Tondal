//
//  ArtworkButton.swift
//  TidalSwift
//

import SwiftUI

struct ArtworkButton: View {
	let url: URL
	let windowTitle: String
	let width: CGFloat
	let accessibilityLabel: String
	
	var body: some View {
		let image = AsyncImage(url: url, maxPixelSize: 640)
			.aspectRatio(contentMode: .fill)
			.frame(width: width, height: width)
			.clipped()
			.cornerRadius(Artwork.cornerRadius)
		#if canImport(AppKit)
		Button {
			ImageWindowController.show(imageUrl: url, title: windowTitle)
		} label: {
			image
				.accessibilityLabel(accessibilityLabel)
				.help(accessibilityLabel)
		}
		.buttonStyle(.plain)
		#else
		image
			.accessibilityHidden(true)
		#endif
	}
}
