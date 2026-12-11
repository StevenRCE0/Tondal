//
//  ContentView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 16.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct ContentView: View {
	@Bindable var loginInfo: LoginInfo
	@Bindable var playlistEditingValues: PlaylistEditingValues
	let viewState: ViewState
	let sortingState: SortingState
	
	let session: Session
	let player: Player
	
	#if os(macOS)
	@Environment(\.openWindow) private var openWindow
	#endif
	
	var body: some View {
		TopDetailView(session: session, player: player)
			.environment(viewState)
			.environment(sortingState)
			.environment(playlistEditingValues)
			.environment(player.playbackInfo)
			.environment(player.queueInfo)
			.environment(player.audioDeviceManager)
			.environment(session.helpers.downloadStatus)
			.background(EmptyView().sheet(isPresented: $loginInfo.showModal) {
				LoginView(loginInfo: loginInfo, viewState: viewState, session: session)
			})
			#if os(macOS)
			.onChange(of: playlistEditingValues.showAddTracksModal) { _, show in
				guard show else { return }
				playlistEditingValues.showAddTracksModal = false
				openWindow(id: AddToPlaylistView.windowID)
			}
			#else
			.background(EmptyView().sheet(isPresented: $playlistEditingValues.showAddTracksModal) {
				AddToPlaylistView(session: session, player: player)
			})
			#endif
			.modifier(PlaylistConfirmations(session: session, playlistEditingValues: playlistEditingValues, viewState: viewState))
			.background(EmptyView().sheet(item: $playlistEditingValues.folderSheet) { sheet in
				PlaylistFolderSheetView(sheet: sheet, playlistEditingValues: playlistEditingValues, viewState: viewState)
			})
			#if canImport(AppKit)
			.touchBar {
				TouchBarView(player: player, playbackInfo: player.playbackInfo)
			}
			.background(WindowReader { window in
				if let window {
					viewState.window = window
					FullScreenWindowDelegate.install(on: window)
					window.titleVisibility = .hidden
					window.titlebarAppearsTransparent = true
					window.styleMask.insert(.fullSizeContentView)
				}
			})
			#endif
	}
}
