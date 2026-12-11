//
//  TopDetailView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 20.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct TopDetailView: View {
    let session: Session
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(QueueInfo.self) private var queueInfo
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var titlebarControlsEnd: CGFloat = 0

    init(session: Session, player: Player) {
        self.session = session
        self.player = player
    }

    var body: some View {
        let selectionBinding = Binding<ViewType?>(
            get: {
                viewState.stack.first?.viewType
                    ?? viewState.stack.last?.viewType
            },
            set: { newValue in
                guard newValue != viewState.stack.first?.viewType else {
                    return
                }
                Task {
                    viewState.clearStack()
                    if let viewType = newValue {
                        viewState.push(view: TidalSwiftView(viewType: viewType))
                    }
                }
            }
        )
        return VStack(spacing: 0) {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                TopView(selection: selectionBinding, session: session, player: player)
                    .navigationSplitViewColumnWidth(
                        min: 200,
                        ideal: 230,
                        max: 280
                    )
            } detail: {
                DetailView(session: session, player: player)
                    .environment(
                        \.leadingTitlebarControlsEnd,
                        titlebarControlsEnd
                    )
                    .frame(
                        minWidth: 720,
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                    .background(detailBackground)
                    #if os(macOS)
                        .ignoresSafeArea(.container, edges: .top)
                    #endif
            }
            #if os(macOS)
                .modifier(HiddenTitleToolbarModifier())
            #endif
            PlayerInfoView(session: session, player: player)
        }
        .frame(minHeight: 540)
        .onChange(of: queueInfo.currentItem, initial: true) { _, newTrack in
            viewState.syncNowPlaying(with: newTrack)
        }
        .onChange(
            of: viewState.stack.last(where: { $0.viewType == .track })?.track
        ) { _, _ in
            viewState.syncNowPlaying(with: queueInfo.currentItem, followsTrack: false)
        }
        .tracksTitlebarControls(columnVisibility: columnVisibility, end: $titlebarControlsEnd)
        .popsColumnOnEscape()
    }

    private var detailBackground: some ShapeStyle {
        #if canImport(AppKit)
            Color(nsColor: .textBackgroundColor)
        #else
            Color(.systemBackground)
        #endif
    }
}

#if os(macOS)
    private struct HiddenTitleToolbarModifier: ViewModifier {
        func body(content: Content) -> some View {
            content
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
    }
#endif
