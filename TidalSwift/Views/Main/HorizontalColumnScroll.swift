//
//  HorizontalColumnScroll.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct HorizontalColumnScrollModifier: ViewModifier {
    private struct ScrollTrigger: Equatable {
        let columnIDs: [String]
        let loadingStates: [LoadingState]
        let request: ColumnScrollRequest?
    }

    let columnIDs: [String]
    let onScrolled: () -> Void
    let loadingStates: [LoadingState]
    let scrollRequest: ColumnScrollRequest?

    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var lastHandledRequest: ColumnScrollRequest?
    @State private var lastScrolledColumnIDs: [String] = []
    @State private var lastTargetIndex: Int = 0

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .task(
                id: ScrollTrigger(
                    columnIDs: columnIDs,
                    loadingStates: loadingStates,
                    request: scrollRequest
                )
            ) {
                guard !columnIDs.isEmpty else { return }

                let targetIndex: Int
                let anchor: UnitPoint
                let isExplicitRequest: Bool
                if let request = scrollRequest, request != lastHandledRequest,
                    let requestedIndex = request.columnID.map({ columnIDs.lastIndex(of: $0) }) ?? 0
                {
                    targetIndex = requestedIndex
                    anchor =
                        requestedIndex == columnIDs.count - 1 ? .trailing : .leading
                    isExplicitRequest = true
                } else if lastScrolledColumnIDs.count != columnIDs.count
                    || lastScrolledColumnIDs.last != columnIDs.last
                {
                    targetIndex = columnIDs.count - 1
                    anchor = .trailing
                    isExplicitRequest = false
                } else {
                    return
                }

                if isExplicitRequest, let request = scrollRequest, !request.scrolls {
                    lastHandledRequest = request
                    lastScrolledColumnIDs = columnIDs
                    onScrolled()
                    return
                }

                let scrollsToStart = isExplicitRequest && scrollRequest?.columnID == nil

                if !scrollsToStart,
                    loadingStates.indices.contains(targetIndex),
                    loadingStates[targetIndex] == .loading
                {
                    return
                }

                await Task.yield()
                guard !Task.isCancelled else { return }

                if isExplicitRequest, let request = scrollRequest {
                    lastHandledRequest = request
                }
                lastScrolledColumnIDs = columnIDs
                let pageDistance = max(1, abs(targetIndex - lastTargetIndex))
                let duration = min(0.8, Double(pageDistance) * 0.55)
                lastTargetIndex = targetIndex

                let targetID = columnIDs[targetIndex]
                withAnimation(.easeOut(duration: duration)) {
                    if scrollsToStart {
                        scrollPosition.scrollTo(edge: .leading)
                    } else {
                        scrollPosition.scrollTo(id: targetID, anchor: anchor)
                    }
                } completion: {
                    if isExplicitRequest {
                        onScrolled()
                    }
                }
            }
    }
}
