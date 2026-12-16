import SwiftUI

struct AudioDeviceSpecification: View {
	let player: Player

	@Environment(AudioDeviceManager.self) private var audioDeviceManager
	@Environment(SonosManager.self) private var sonosManager

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: Popover.sectionSpacing) {
				AudioDeviceColumnHeader(title: "Specification")

				if let room = sonosManager.activeGroup?.coordinator {
					sonosSpecification(for: room)
				} else if let device = audioDeviceManager.activeDevice {
					VStack(alignment: .leading, spacing: Popover.sectionSpacing) {
						HStack(alignment: .top, spacing: Popover.columnSpacing) {
							specRow(label: "Audio Device", value: device.name)
							Spacer(minLength: 8)
							specRow(
								label: "Transport Type",
								value: device.transportType,
								alignment: .trailing
							)
						}
						HStack(alignment: .top, spacing: Popover.columnSpacing) {
							specRow(
								label: "Manufacturer",
								value: device.manufacturer
							)
							Spacer(minLength: 8)
							specRow(
								label: "Volume Control",
								value: device.supportsVolumeControl
									? "Supported" : "Fixed",
								alignment: .trailing
							)
						}
						HStack(alignment: .top, spacing: Popover.columnSpacing) {
							specRow(
								label: "Channel Layout",
								value: device.channelLayoutDescription
							)
							Spacer(minLength: 8)
						}
						let bitDepths = bitDepthOptions(for: device)
						if !bitDepths.isEmpty {
							formatOptionsRow(
								title: "Bit Depths",
								options: bitDepths
							)
						}
						let sampleRates = sampleRateOptions(for: device)
						if !sampleRates.isEmpty {
							formatOptionsRow(
								title: "Sample Rates",
								options: sampleRates
							)
						}
						if playingFormat != nil {
							formatLegend
								.padding(.top)
						}
					}
				} else {
					Text("No active audio device")
						.font(.system(size: 12))
						.foregroundStyle(.secondary)
				}
			}
			.padding(Popover.padding)
		}
	}

	private func sonosSpecification(for room: SonosRoomInfo) -> some View {
		VStack(alignment: .leading, spacing: Popover.sectionSpacing) {
			HStack(alignment: .top, spacing: Popover.columnSpacing) {
				specRow(label: "Audio Device", value: room.name)
				Spacer(minLength: 8)
				specRow(label: "Transport Type", value: "Network", alignment: .trailing)
			}
			HStack(alignment: .top, spacing: Popover.columnSpacing) {
				specRow(label: "Manufacturer", value: "Sonos")
				Spacer(minLength: 8)
				specRow(
					label: "Model",
					value: room.model.isEmpty ? "Unknown" : room.model,
					alignment: .trailing
				)
			}
			HStack(alignment: .top, spacing: Popover.columnSpacing) {
				specRow(label: "Speaker Setup", value: room.kindLabel)
				Spacer(minLength: 8)
				specRow(label: "IP Address", value: room.ip, alignment: .trailing)
			}
			if !room.software.isEmpty {
				specRow(label: "Software Version", value: room.software)
			}
		}
	}

	private var playingFormat: Player.StreamFormat? {
		let format = player.currentStreamFormat
		return format.trackID != nil ? format : nil
	}

	private func bitDepthOptions(for device: AudioOutputDevice)
		-> [FormatOption]
	{
		let playingLabel = playingFormat.flatMap { format in
			format.bitDepth.map { format.isFloat ? "\($0)-Bit Float" : "\($0)-Bit" }
		}
		var options = device.bitDepths.map { depth in
			FormatOption(
				label: depth,
				isDeviceCurrent: depth == device.currentBitDepth,
				isPlaying: depth == playingLabel,
				isSupported: true
			)
		}
		if let playingLabel, !device.bitDepths.contains(playingLabel) {
			options.append(
				FormatOption(
					label: playingLabel,
					isDeviceCurrent: false,
					isPlaying: true,
					isSupported: false
				)
			)
			options.sort {
				Self.leadingNumber(of: $0.label)
					< Self.leadingNumber(of: $1.label)
			}
		}
		return options
	}

	private func sampleRateOptions(for device: AudioOutputDevice)
		-> [FormatOption]
	{
		let playingRate = playingFormat?.sampleRate
		var rates = device.supportedSampleRates.map {
			(rate: $0, isSupported: true)
		}
		if let playingRate,
			!rates.contains(where: { abs($0.rate - playingRate) < 1.0 })
		{
			rates.append((rate: playingRate, isSupported: false))
			rates.sort { $0.rate < $1.rate }
		}
		return rates.map { rate, isSupported in
			FormatOption(
				label: String(format: "%.1f kHz", rate / 1000.0),
				isDeviceCurrent: isSupported
					&& abs(rate - device.currentSampleRate) < 1.0,
				isPlaying: playingRate.map { abs(rate - $0) < 1.0 } ?? false,
				isSupported: isSupported
			)
		}
	}

	private static func leadingNumber(of label: String) -> Int {
		Int(label.prefix(while: \.isNumber)) ?? 0
	}

	private func formatOptionsRow(title: String, options: [FormatOption])
		-> some View
	{
		VStack(alignment: .leading, spacing: Metadata.fieldSpacing) {
			Text(title)
				.font(.system(size: 11))
				.foregroundStyle(.secondary)
			FormatGrid(options: options, lineColor: Self.gridLineColor) { option in
				Text(option.label)
					.font(
						.system(
							size: 11,
							weight: option.isDeviceCurrent || option.isPlaying
								? .semibold : .regular
						).monospacedDigit()
					)
					.foregroundStyle(
						!option.isSupported
							? AnyShapeStyle(.tertiary)
							: option.isDeviceCurrent || option.isPlaying
								? AnyShapeStyle(.primary)
								: AnyShapeStyle(.secondary)
					)
					.lineLimit(1)
					.fixedSize()
					.frame(maxWidth: .infinity, maxHeight: .infinity)
					.background {
						ZStack {
							cellFill(for: option)
							if option.isDeviceCurrent && option.isPlaying {
								DiagonalStripes(color: Color.blue.opacity(FormatSwatch.fillOpacity), stripeWidth: 6)
							}
						}
					}
					.overlay {
						if option.isDeviceCurrent && option.isPlaying {
							Rectangle()
								.strokeBorder(Color.blue.opacity(FormatSwatch.strokeOpacity), lineWidth: 1.5)
						}
					}
					.help(option.helpText)
			}
		}
	}

	private static var gridLineColor: Color {
		#if canImport(AppKit)
			Color(nsColor: .gridColor)
		#else
			Color(.opaqueSeparator)
		#endif
	}

	private var deviceFormatColor: Color {
		audioDeviceManager.isDirectModeEnabled ? .green : .secondary
	}

	private func cellFill(for option: FormatOption) -> Color {
		if option.isDeviceCurrent {
			return deviceFormatColor.opacity(FormatSwatch.fillOpacity)
		}
		if option.isPlaying {
			return Color.blue.opacity(FormatSwatch.fillOpacity)
		}
		return .clear
	}

	private var formatLegend: some View {
		HStack(spacing: Popover.sectionSpacing) {
			Spacer()
			HStack(spacing: Inline.spacing) {
				legendSwatch(Color.blue.opacity(FormatSwatch.legendOpacity))
				Text("Playing")
			}
			HStack(spacing: Inline.spacing) {
				legendSwatch(deviceFormatColor.opacity(FormatSwatch.legendOpacity))
				Text("Device")
			}
		}
		.font(.system(size: 10))
		.foregroundStyle(.secondary)
	}

	private func legendSwatch(_ fill: Color) -> some View {
		Rectangle()
			.fill(fill)
			.strokeBorder(Self.gridLineColor, lineWidth: 0.5)
			.frame(width: 10, height: 8)
	}

	private func specRow(label: String, value: String, alignment: HorizontalAlignment = .leading) -> some View {
		MetadataItem(label: label, value: value, alignment: alignment)
			.lineLimit(1)
	}
}
