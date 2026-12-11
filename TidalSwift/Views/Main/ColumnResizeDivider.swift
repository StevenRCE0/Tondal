//
//  ColumnResizeDivider.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct ColumnResizeDivider: View {
    var showsGrabber: Bool = false
    var hitZoneWidth: CGFloat = 7
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (CGFloat) -> Void
    let onReset: () -> Void

    @State private var isHovering = false

    var body: some View {
        Divider()
            .overlay(alignment: showsGrabber ? .trailing : .center) {
                ZStack(alignment: showsGrabber ? .trailing : .center) {
                    Color.clear
                        .frame(width: hitZoneWidth)
                    if showsGrabber {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(
                                Color.primary.opacity(isHovering ? 0.38 : 0.18)
                            )
                            .frame(width: 3, height: 28)
                            .padding(.trailing, 3)
                    }
                }
                .contentShape(.rect)
                #if canImport(AppKit)
                    .onHover { hovering in
                        isHovering = hovering
                        if hovering {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                #endif
                .onTapGesture(count: 2) {
                    onReset()
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            onDragChanged(value.translation.width)
                        }
                        .onEnded { value in
                            onDragEnded(value.translation.width)
                        }
                )
            }
    }
}
