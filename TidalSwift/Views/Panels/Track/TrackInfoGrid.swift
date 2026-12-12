import SwiftUI

struct TrackInfoGrid: View {
	let track: MediaTrack
	let playingFormat: Player.StreamFormat?
	
	var body: some View {
		LazyVGrid(
			columns: [GridItem(.adaptive(minimum: 120), spacing: Panel.sectionSpacing, alignment: .topLeading)],
			alignment: .leading,
			spacing: Panel.contentSpacing
		) {
			if let trackNumber = track.trackNumber {
				item(label: "Track", value: "\(trackNumber)")
			}
			if let discNumber = track.discNumber {
				item(label: "Disc", value: "\(discNumber)")
			}
			item(label: "Duration", value: secondsToHoursMinutesSecondsString(seconds: Int(track.duration.rounded())))
			item(label: "Quality", value: qualityTitle)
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
	
	private var qualityTitle: String {
		switch track.bestQuality {
		case .hiResLossless: "Hi-Res Lossless"
		case .lossless: "Lossless"
		case .lossyHigh: "High"
		case .lossyLow: "Low"
		case nil: "Standard"
		}
	}
	
	private func bitDepthString(of format: Player.StreamFormat) -> String {
		if let bitDepth = format.bitDepth {
			return format.isFloat ? "\(bitDepth)-bit float" : "\(bitDepth)-bit"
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
