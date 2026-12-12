//
//  QueueInfo.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation

@Observable
final class QueueInfo {
	@ObservationIgnored var nonShuffledQueue = [MediaTrack]()
	var queue = [MediaTrack]() {
		didSet {
			hasUnsavedChanges = true
		}
	}
	var currentIndex: Int = 0 {
		didSet {
			hasUnsavedChanges = true
		}
	}
	
	var history: [MediaTrack] = []
	@ObservationIgnored var maxHistoryItems: Int = 100
	
	@ObservationIgnored var hasUnsavedChanges = false
	
	var currentItem: MediaTrack? {
		queue.element(at: currentIndex)
	}
	
	func addToHistory(track: MediaTrack) {
		// Ensure Track only exists once in History
		history.removeAll(where: { $0 == track })
		
		history.append(track)
		
		// Enforce Maximum
		if history.count >= maxHistoryItems {
			history.removeFirst(history.count - maxHistoryItems)
		}
	}
	
	func clearHistory() {
		history.removeAll()
	}
}
