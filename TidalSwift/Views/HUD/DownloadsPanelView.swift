//
//  DownloadsPanelView.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct DownloadsPanelView: View {
	@Environment(DownloadStatus.self) private var downloadStatus
	@Environment(Offline.self) private var offline
	
	var body: some View {
		VStack(alignment: .leading, spacing: Popover.sectionSpacing) {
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
					LazyVStack(spacing: Popover.contentSpacing) {
						ForEach(downloadStatus.tasks) { task in
							DownloadTaskRow(task: task)
						}
					}
				}
			}
		}
		.padding(Popover.padding)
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

struct DownloadTaskRow: View {
	let task: DownloadTask
	
	var body: some View {
		VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
			HStack(spacing: Popover.itemSpacing) {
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
		.padding(.horizontal, ListRow.horizontalPadding)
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
