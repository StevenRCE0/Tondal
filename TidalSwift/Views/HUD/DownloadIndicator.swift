//
//  DownloadIndicator.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 03.12.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct DownloadIndicator: View {
	var isExpanded = false
	var action: () -> Void = {}
	
	@Environment(DownloadStatus.self) private var downloadStatus
	
	var body: some View {
		Button(action: action) {
			Group {
				if let fraction {
					Image(systemName: "arrow.down.circle", variableValue: fraction)
						.drawsVariableValue()
						.foregroundStyle(.blue)
						.accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
				} else {
					ProgressView()
						.controlSize(.small)
						.scaleEffect(0.75)
				}
			}
			.frame(width: 16, height: 16)
			.contentShape(.rect)
			.accessibilityLabel("Downloads")
		}
		.buttonStyle(.plain)
		.help("Downloads")
	}
	
	private var fraction: Double? {
		downloadStatus.tasks.first?.fraction
	}
}

extension View {
	@ViewBuilder
	func drawsVariableValue() -> some View {
		if #available(macOS 26, iOS 26, visionOS 26, *) {
			symbolVariableValueMode(.draw)
		} else {
			self
		}
	}
}

extension DownloadTask {
	var fraction: Double? {
		if let video, video.count > 0 {
			return (Double(video.index - 1) + (progress ?? 0)) / Double(video.count)
		}
		if let track, track.count > 0 {
			return Double(track.index - 1) / Double(track.count)
		}
		return progress
	}
}

struct DownloadIndicator_Previews: PreviewProvider {
	static var previews: some View {
		DownloadIndicator()
	}
}
