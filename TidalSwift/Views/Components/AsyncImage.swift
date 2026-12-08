//
//  AsyncImage.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 28.09.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI

/// Replaces `SwiftUI.AsyncImage` so every image in the app works in lazy grids and lists.
///
/// `SwiftUI.AsyncImage` cancels its download when the view scrolls out of sight, keeps the
/// resulting cancellation error as its phase and never retries for the same URL.
/// Scrolling fast therefore leaves images missing for good. This version restarts
/// the download whenever the view appears again and keeps decoded images in memory.
/// It always shows the image resizable and scaled to fit, with a rectangle as placeholder.
struct AsyncImage: View {
	private enum Phase {
		case empty
		case success(Image)
		case failure
	}
	
	let url: URL
	let maxPixelSize: Int?
	
	@State private var task: Task<Void, Never>? = nil
	@State private var phase: Phase
	
	init(url: URL, maxPixelSize: Int? = nil) {
		self.url = url
		self.maxPixelSize = maxPixelSize
		if let cached = ArtworkCache.shared.cachedPlatformImage(for: url, maxPixelSize: maxPixelSize) {
			_phase = State(initialValue: .success(Image(artworkPlatformImage: cached)))
		} else {
			_phase = State(initialValue: .empty)
		}
	}
	
	var body: some View {
		Group {
			switch phase {
			case .success(let image): image.resizable().scaledToFit()
			case .failure, .empty: Color.primary.opacity(0.08)
			}
		}
		.onAppear {
			// Covers the first appearance as well as loads that failed or were cancelled by disappearing
			if case .success = phase { return }
			load()
		}
		.onChange(of: url) { _, _ in
			load()
		}
		.onChange(of: maxPixelSize) { _, _ in
			load()
		}
		.onDisappear {
			task?.cancel()
		}
	}
	
	private func load() {
		self.task?.cancel()
		
		// Synchronously set cached image if available
		if let cached = ArtworkCache.shared.cachedPlatformImage(for: url, maxPixelSize: maxPixelSize) {
			self.phase = .success(Image(artworkPlatformImage: cached))
			return
		}
		phase = .empty
		
		// Asynchronously load image
		self.task = Task {
			var attempt = 0
			while !Task.isCancelled {
				if let image = await ArtworkCache.shared.platformImage(from: url, maxPixelSize: maxPixelSize) {
					guard !Task.isCancelled else { return }
					self.phase = .success(Image(artworkPlatformImage: image))
					return
				}
				// Real network errors get a few delayed retries; cancellation ends the task and the next appearance starts over
				attempt += 1
				guard attempt < 3 else { break }
				try? await Task.sleep(for: .seconds(attempt))
			}
			guard !Task.isCancelled else { return }
			self.phase = .failure
		}
	}
}

private extension Image {
	init(artworkPlatformImage: ArtworkPlatformImage) {
		#if canImport(AppKit)
		self.init(nsImage: artworkPlatformImage)
		#else
		self.init(uiImage: artworkPlatformImage)
		#endif
	}
}
