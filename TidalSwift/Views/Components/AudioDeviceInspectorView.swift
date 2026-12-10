//
//  AudioDeviceInspectorView.swift
//  TidalSwift
//
//  Created by Antigravity on 08.12.26.
//

import SwiftUI

/// Three-column Audio Device panel displayed above the bottom player bar when expanded:
/// 1. Device selector, 2. Hardware specification, 3. Direct Audio options.
struct AudioDevicePanelView: View {
    let player: Player

    @Environment(AudioDeviceManager.self) private var audioDeviceManager

    private var panelBackground: Color {
        #if canImport(AppKit)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(.systemBackground)
        #endif
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            deviceSelectorColumn
                .frame(
                    minWidth: 220,
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: .topLeading
                )

            Divider()

            specificationColumn
                .frame(
                    minWidth: 260,
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: .topLeading
                )

            Divider()

            optionsColumn
                .frame(
                    minWidth: 220,
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: .topLeading
                )
        }
        // The player bar gives it its height
        .frame(maxHeight: .infinity)
        .background(panelBackground)
    }

    private var deviceSelectorColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                columnHeader("Audio Devices")
                VStack(spacing: 3) {
                    ForEach(audioDeviceManager.outputDevices) { device in
                        let isActive =
                            audioDeviceManager.activeDevice?.uid == device.uid
                        Button {
                            audioDeviceManager.select(device: device)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: device.iconName)
                                    .font(.system(size: 12))
                                    .foregroundStyle(
                                        isActive ? .primary : .secondary
                                    )
                                    .frame(width: 16, alignment: .center)
                                Text(device.name)
                                    .font(
                                        .system(
                                            size: 12,
                                            weight: isActive
                                                ? .medium : .regular
                                        )
                                    )
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(
                                    cornerRadius: 6,
                                    style: .continuous
                                )
                                .fill(
                                    isActive
                                        ? Color.primary.opacity(0.08)
                                        : Color.clear
                                )
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
    }

    private var specificationColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                columnHeader("Specification")

                if let device = audioDeviceManager.activeDevice {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 16) {
                            specRow(label: "Audio Device", value: device.name)
                            Spacer(minLength: 8)
                            specRow(
                                label: "Transport Type",
                                value: device.transportType,
                                alignment: .trailing
                            )
                        }
                        HStack(alignment: .top, spacing: 16) {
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
                        HStack(alignment: .top, spacing: 16) {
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
            .padding(16)
        }
    }

    private var optionsColumn: some View {
        @Bindable var audioDeviceManager = audioDeviceManager

        return VStack(alignment: .leading, spacing: 12) {
            columnHeader("Options")

            Toggle(
                "Direct Mode (Match Sample Rate & Bit Depth)",
                isOn: $audioDeviceManager.isDirectModeEnabled
            )
            #if canImport(AppKit)
                .toggleStyle(.checkbox)
            #endif
            .controlSize(.small)

            Toggle(
                "Exclusive (Hog) Mode",
                isOn: $audioDeviceManager.isExclusiveModeEnabled
            )
            #if canImport(AppKit)
                .toggleStyle(.checkbox)
            #endif
            .controlSize(.small)
            .disabled(!audioDeviceManager.isDirectModeEnabled)

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor(for: audioDeviceManager))
                        .frame(width: 6, height: 6)
                    Text(statusText(for: audioDeviceManager))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if audioDeviceManager.isHogModeActive,
                   let halFormat = audioDeviceManager.activeHALFormatDescription {
                    Text(halFormat)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 12)
                } else if let error = audioDeviceManager.exclusiveModeError {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 12)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func columnHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    /// The format of what plays, once its stream is loaded
    private var playingFormat: Player.StreamFormat? {
        let format = player.currentStreamFormat
        return format.trackID != nil ? format : nil
    }

    /// The device's bit depths, plus the playing one in grey if the device doesn't offer it
    private func bitDepthOptions(for device: AudioOutputDevice)
        -> [FormatOption]
    {
        // Same label as the device's integer formats
        let playingLabel = playingFormat?.bitDepth.map { "\($0)-Bit" }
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

    /// The device's sample rates, plus the playing one in grey if the device doesn't offer it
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

    /// A row of the formats a device offers: the device's current one bold with a green (Direct Mode) or grey dot,
    /// the playing one with a blue dot, and one the device doesn't offer greyed out
    /// A grid of the formats a device offers. The device's current format is filled green in Direct Mode and grey
    /// otherwise, the playing one blue, and one the device doesn't offer is greyed out.
    private func formatOptionsRow(title: String, options: [FormatOption])
        -> some View
    {
        VStack(alignment: .leading, spacing: 4) {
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
                                DiagonalStripes(color: Color.blue.opacity(0.18), stripeWidth: 6)
                            }
                        }
                    }
                    .overlay {
                        // The device's format playing as is: its fill with a blue edge
                        if option.isDeviceCurrent && option.isPlaying {
                            Rectangle()
                                .strokeBorder(Color.blue.opacity(0.6), lineWidth: 1.5)
                        }
                    }
                    .help(option.helpText)
            }
        }
    }

    /// Solid, so the edges cells share don't come out darker where their outlines overlap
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
            return deviceFormatColor.opacity(0.18)
        }
        if option.isPlaying {
            return Color.blue.opacity(0.18)
        }
        return .clear
    }

    private var formatLegend: some View {
        HStack(spacing: 10) {
            Spacer()
            HStack(spacing: 4) {
                legendSwatch(Color.blue.opacity(0.36))
                Text("Playing")
            }
            HStack(spacing: 4) {
                legendSwatch(deviceFormatColor.opacity(0.36))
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

    private func specRow(
        label: String,
        value: String,
        alignment: HorizontalAlignment = .leading
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12))
                .lineLimit(1)
        }
    }

    private func statusColor(for manager: AudioDeviceManager) -> Color {
        // Hog mode is what makes playback exclusive: no other process reaches the device while it is held, whether or
        // not the device offers non-mixable formats (built-in speakers and most USB devices never do)
        if manager.isDirectModeEnabled && manager.isHogModeActive {
            return .green
        } else if manager.isDirectModeEnabled {
            return .orange
        } else {
            return .secondary
        }
    }

    private func statusText(for manager: AudioDeviceManager) -> String {
        if manager.isDirectModeEnabled && manager.isHogModeActive {
            return manager.isIntegerModeActive
                ? "Exclusive HAL · Integer Mode"
                : "Exclusive HAL active"
        } else if manager.isDirectModeEnabled && manager.isExclusiveModeEnabled {
            return manager.exclusiveModeError != nil
                ? "Sample rate matching (exclusive unavailable)"
                : "Exclusive HAL armed"
        } else if manager.isDirectModeEnabled {
            return "Sample rate matching active"
        } else {
            return "System mixer output"
        }
    }
}

private struct DiagonalStripes: View {
    let color: Color
    let stripeWidth: CGFloat

    var body: some View {
        Canvas { context, size in
            let diag = hypot(size.width, size.height)
            let period = stripeWidth * 2
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: .degrees(45))
            var x = -diag
            while x < diag {
                context.fill(
                    Path(CGRect(x: x, y: -diag, width: stripeWidth, height: diag * 2)),
                    with: .color(color)
                )
                x += period
            }
        }
        .clipped()
    }
}

private struct FormatOption: Identifiable {
    let label: String
    /// What the device is set to
    let isDeviceCurrent: Bool
    /// What the playing stream has
    let isPlaying: Bool
    /// False for a playing format the device doesn't offer
    let isSupported: Bool

    var id: String { label }

    var helpText: String {
        switch (isDeviceCurrent, isPlaying, isSupported) {
        case (_, true, false): "Playing, but the device doesn't support it"
        case (true, true, _): "Playing, and the device is set to it"
        case (true, false, _): "The device is set to it"
        case (false, true, _):
            "Playing, but the device is set to another format"
        default: "Supported by the device"
        }
    }
}

/// Cells of equal width in as many columns as fit, each outlined on all four sides.
/// Every cell's frame is one pixel larger than its share, and neighbours overlap by that pixel,
/// so shared edges stay one line. Widths are whole pixels, so every line lands on one.
private struct FormatGrid<Cell: View>: View {
    let options: [FormatOption]
    let lineColor: Color
    @ViewBuilder let cell: (FormatOption) -> Cell

    private let minimumCellWidth: CGFloat = 76
    private let rowHeight: CGFloat = 24

    @State private var width: CGFloat = 0
    @Environment(\.displayScale) private var displayScale

    private var pixel: CGFloat {
        1 / displayScale
    }

    private var columnCount: Int {
        max(1, Int((width - pixel) / minimumCellWidth))
    }

    private var rowCount: Int {
        (options.count + columnCount - 1) / columnCount
    }

    /// The share of the width each cell gets, rounded down to whole pixels
    private var cellWidth: CGFloat {
        (((width - pixel) / CGFloat(columnCount)) * displayScale).rounded(.down) / displayScale
    }

    var body: some View {
        VStack(alignment: .leading, spacing: -pixel) {
            ForEach(0..<rowCount, id: \.self) { row in
                HStack(spacing: -pixel) {
                    ForEach(rowOptions(row)) { option in
                        cell(option)
                            .frame(width: cellWidth + pixel, height: rowHeight + pixel)
                            .border(lineColor, width: pixel)
                    }
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: CGFloat(rowCount) * rowHeight + pixel)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
    }

    private func rowOptions(_ row: Int) -> ArraySlice<FormatOption> {
        let start = row * columnCount
        return options[start..<min(start + columnCount, options.count)]
    }
}
