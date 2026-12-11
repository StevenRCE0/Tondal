//
//  DetailView.swift
//  TidalSwift
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "DetailView")

struct DetailView: View {
    let session: Session
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo

    @State private var columnWidths: [String: CGFloat] = [:]
    @State private var shownColumnIDs: [String] = []
    @State private var collapsedColumnIDs: Set<String> = []
    @State private var activeDragID: String? = nil
    @State private var activeDragDelta: CGFloat = 0
    @State private var dragStartWidth: CGFloat = 0
    @State private var availableWidth: CGFloat = 800

    init(session: Session, player: Player) {
        self.session = session
        self.player = player
        logger.debug("init DetailView")
    }

    var body: some View {
        Group {
            if viewState.stack.isEmpty {
                Color.clear
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(
                            Array(viewState.stack.enumerated()),
                            id: \.element.id
                        ) { index, item in
                            let baseWidth = columnWidth(
                                for: item,
                                availableWidth: availableWidth
                            )
                            let liveWidth =
                                activeDragID == item.id
                                ? max(280, dragStartWidth + activeDragDelta)
                                : baseWidth
                            let isLastColumn = item.id == viewState.stack.last?.id

                            ColumnContent(item: item, session: session, player: player)
                            .environment(\.columnID, item.id)
                            .environment(\.isFirstColumn, index == 0)
                            .frame(width: liveWidth)
                            .frame(maxHeight: .infinity)
                            .opacity(isCollapsed(item) ? 0 : 1)
                            .animation(Column.collapseAnimation, value: isCollapsed(item))
                            .frame(width: isCollapsed(item) ? 0 : liveWidth, alignment: .leading)
                            .clipped()
                            .id(item.id)

                            ColumnResizeDivider(
                                showsGrabber: index > 0 && isLastColumn,
                                hitZoneWidth: isLastColumn ? 15 : 7,
                                onDragChanged: { delta in
                                    var transaction = Transaction()
                                    transaction.disablesAnimations = true
                                    withTransaction(transaction) {
                                        if activeDragID != item.id {
                                            activeDragID = item.id
                                            dragStartWidth = baseWidth
                                        }
                                        activeDragDelta = delta
                                    }
                                },
                                onDragEnded: { delta in
                                    let finalWidth = max(
                                        280,
                                        dragStartWidth + delta
                                    )
                                    var transaction = Transaction()
                                    transaction.disablesAnimations = true
                                    withTransaction(transaction) {
                                        columnWidths[item.id] = finalWidth
                                        activeDragID = nil
                                        activeDragDelta = 0
                                    }
                                },
                                onReset: {
                                    withAnimation(Column.animation) {
                                        columnWidths.removeValue(forKey: item.id)
                                        if activeDragID == item.id {
                                            activeDragID = nil
                                            activeDragDelta = 0
                                        }
                                    }
                                }
                            )
                        }
                    }
                    .scrollTargetLayout()
                    .frame(
                        minWidth: availableWidth,
                        maxHeight: .infinity,
                        alignment: .leading
                    )
                    .onChange(of: viewState.stack.map(\.id), initial: true) { _, ids in
                        collapseInsertedColumns(ids)
                    }
                }
                .modifier(
                    HorizontalColumnScrollModifier(
                        columnIDs: viewState.stack.map(\.id),
                        onScrolled: growCollapsedColumns,
                        loadingStates: viewState.stack.map(\.loadingState),
                        scrollRequest: viewState.scrollRequest
                    )
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(availableWidth - newWidth) > 1 {
                availableWidth = newWidth
            }
        }
        #if canImport(AppKit)
            .onExitCommand {
                if viewState.stack.count > 1 {
                    viewState.pop()
                }
            }
        #endif
    }

    private func columnWidth(for item: TidalSwiftView, availableWidth: CGFloat) -> CGFloat
    {
        if let customWidth = columnWidths[item.id] {
            return customWidth
        }
        if item.viewType == .track {
            return max(
                availableWidth * 0.50,
                min(availableWidth * 0.80, availableWidth - 240) - Column.contentInset * 2
            )
        }
        return max(availableWidth * 0.80, 380)
    }

    private func isCollapsed(_ item: TidalSwiftView) -> Bool {
        collapsedColumnIDs.contains(item.id) || isInsertedInMiddle(item)
    }

    private func isInsertedInMiddle(_ item: TidalSwiftView) -> Bool {
        guard !shownColumnIDs.isEmpty,
            viewState.stack.count > shownColumnIDs.count,
            !shownColumnIDs.contains(item.id),
            let index = viewState.index(ofColumn: item.id),
            index >= scrollTargetIndex ?? 0
        else { return false }
        return viewState.stack[(index + 1)...].contains { shownColumnIDs.contains($0.id) }
    }

    private var scrollTargetIndex: Int? {
        guard let request = viewState.scrollRequest else { return nil }
        guard let columnID = request.columnID else { return 0 }
        return viewState.index(ofColumn: columnID)
    }

    private func collapseInsertedColumns(_ ids: [String]) {
        for item in viewState.stack where isInsertedInMiddle(item) {
            collapsedColumnIDs.insert(item.id)
            let columnID = item.id
            Task {
                try? await Task.sleep(for: .seconds(5))
                if collapsedColumnIDs.contains(columnID) {
                    growCollapsedColumns()
                }
            }
        }
        collapsedColumnIDs.formIntersection(ids)
        shownColumnIDs = ids
    }

    private func growCollapsedColumns() {
        guard !collapsedColumnIDs.isEmpty else { return }
        withAnimation(Column.collapseAnimation) {
            collapsedColumnIDs.removeAll()
        }
    }
}
