//
//  FormatGrid.swift
//  TidalSwift
//

import SwiftUI

struct DiagonalStripes: View {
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

struct FormatOption: Identifiable {
    let label: String
    let isDeviceCurrent: Bool
    let isPlaying: Bool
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

struct FormatGrid<Cell: View>: View {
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
