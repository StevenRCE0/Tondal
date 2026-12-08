//
//  DownloadIndicator.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 03.12.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

/// Shown in the player bar while downloads run. Clicking it opens the downloads panel.
struct DownloadIndicator: View {
	var isExpanded = false
	var action: () -> Void = {}
	
	@Environment(DownloadStatus.self) private var downloadStatus
	@Environment(Offline.self) private var offline
	
	var body: some View {
		if offline.isSyncing || !downloadStatus.tasks.isEmpty {
			Button(action: action) {
				// Fills with the progress once there is one, otherwise sweeps to show activity
				Image(systemName: "arrow.down.circle", variableValue: fraction)
					.symbolEffect(.variableColor.iterative, isActive: fraction == nil)
					.foregroundStyle(isExpanded ? Color.accentColor : .secondary)
					.accessibilityLabel("Downloads")
					.accessibilityValue(fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "")
			}
			.buttonStyle(.plain)
			.help("Downloads")
		}
	}
	
	/// The first download's, as the sync runs one at a time
	private var fraction: Double? {
		downloadStatus.tasks.first?.fraction
	}
}

/// The running downloads, in the panel above the player bar
struct DownloadsPanelView: View {
	@Environment(DownloadStatus.self) private var downloadStatus
	@Environment(Offline.self) private var offline
	
	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Downloads")
				.font(.system(size: 11, weight: .semibold))
				.foregroundStyle(.secondary)
				.textCase(.uppercase)
			
			if downloadStatus.tasks.isEmpty {
				Spacer()
				HStack {
					Spacer()
					Text(offline.isSyncing ? "Checking for Changes…" : "No Downloads")
						.font(.system(size: 12))
						.foregroundStyle(.secondary)
					Spacer()
				}
				Spacer()
			} else {
				ScrollView {
					LazyVStack(spacing: 12) {
						ForEach(downloadStatus.tasks) { task in
							DownloadTaskRow(task: task)
						}
					}
				}
			}
		}
		.padding(16)
		.frame(maxHeight: .infinity, alignment: .top)
		.background(panelBackground)
	}
	
	private var panelBackground: Color {
		#if canImport(AppKit)
		Color(nsColor: .windowBackgroundColor)
		#else
		Color(.systemBackground)
		#endif
	}
}

private struct DownloadTaskRow: View {
	let task: DownloadTask
	
	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 8) {
				Text(task.title)
					.font(.system(size: 12, weight: .semibold))
					.lineLimit(1)
				Spacer(minLength: 8)
				if let fraction {
					Text(fraction.formatted(.percent.precision(.fractionLength(0))))
						.font(.system(size: 11).monospacedDigit())
						.foregroundStyle(.secondary)
				}
			}
			ForEach(steps, id: \.self) { step in
				Text(step)
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
			if let fraction {
				ProgressView(value: fraction)
					.progressViewStyle(.linear)
			} else {
				ProgressView()
					.progressViewStyle(.linear)
			}
		}
		.padding(.horizontal, 8)
	}
	
	private var steps: [String] {
		[
			task.album.map { "Album \(describe($0))" },
			task.track.map { "Track \(describe($0))" },
			task.video.map { "Video \(describe($0))" },
		]
			.compactMap { $0 }
	}
	
	private var fraction: Double? {
		task.fraction
	}
	
	private func describe(_ step: DownloadTask.Step) -> String {
		"\(step.index) of \(step.count) “\(step.title)”"
	}
}

private extension DownloadTask {
	/// Within the current video while one downloads, otherwise through the tracks
	var fraction: Double? {
		if let progress {
			return progress
		}
		if let track, track.count > 0 {
			return Double(track.index - 1) / Double(track.count)
		}
		return nil
	}
}

private struct DownloadIndicator_Previews: PreviewProvider {
	static var previews: some View {
		DownloadIndicator()
	}
}
