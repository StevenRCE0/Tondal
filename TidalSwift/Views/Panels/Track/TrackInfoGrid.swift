//
//  TrackInfoGrid.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct TrackInfoGrid: View {
	let track: Track
	let playingFormat: Player.StreamFormat?
	
	var body: some View {
		LazyVGrid(
			columns: [GridItem(.adaptive(minimum: 120), spacing: Panel.sectionSpacing, alignment: .topLeading)],
			alignment: .leading,
			spacing: Panel.contentSpacing
		) {
			item(label: "Track", value: "\(track.trackNumber)")
			item(label: "Disc", value: "\(track.volumeNumber)")
			item(label: "Duration", value: secondsToHoursMinutesSecondsString(seconds: track.duration))
			item(label: "Quality", value: track.audioQuality?.rawValue ?? "Standard")
			if let playingFormat {
				Group {
					item(label: "Bit Depth", value: bitDepthString(of: playingFormat))
					item(label: "Sample Rate", value: playingFormat.sampleRate.map(sampleRateString) ?? "–")
				}
				.help("The format the track plays in")
			}
			if let version = track.version, !version.isEmpty {
				item(label: "Version", value: version)
			}
		}
		.padding(.top, Metadata.fieldSpacing)
	}
	
	private func bitDepthString(of format: Player.StreamFormat) -> String {
		if let bitDepth = format.bitDepth {
			return "\(bitDepth)-bit"
		}
		switch format.codec {
		case "AAC", "E-AC-3", "Dolby Atmos":
			return "Lossy (\(format.codec!))"
		default:
			return "–"
		}
	}
	
	private func sampleRateString(_ sampleRate: Double) -> String {
		let kHz = sampleRate / 1000
		return kHz.rounded() == kHz ? "\(Int(kHz)) kHz" : String(format: "%.1f kHz", kHz)
	}
	
	private func item(label: String, value: String) -> some View {
		MetadataItem(label: label, value: value)
			.frame(maxWidth: .infinity, alignment: .leading)
	}
}
