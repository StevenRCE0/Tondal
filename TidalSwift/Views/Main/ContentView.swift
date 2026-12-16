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
	let loginInfo: LoginInfo?
	@Bindable var playlistEditingValues: PlaylistEditingValues
	let viewState: ViewState
	let sortingState: SortingState
	
	let player: Player
	let windowValue: AccountWindowValue
	
	#if os(macOS)
	@Environment(\.openWindow) private var openWindow
	#endif
	
	var body: some View {
		TopDetailView(player: player)
			.environment(viewState)
			.environment(sortingState)
			.environment(playlistEditingValues)
			.environment(player.playbackInfo)
			.environment(player.queueInfo)
			.environment(player.audioDeviceManager)
			.environment(player.sonosManager)
			.environment(viewState.session?.helpers.downloadStatus)
			.environment(loginInfo)
			#if os(macOS)
			.onChange(of: playlistEditingValues.showAddTracksModal) { _, show in
				guard show else { return }
				playlistEditingValues.showAddTracksModal = false
				openWindow(id: AddToPlaylistView.windowID, value: windowValue)
			}
			#else
			.background(EmptyView().sheet(isPresented: $playlistEditingValues.showAddTracksModal) {
				AddToPlaylistView(player: player)
			})
			#endif
			.modifier(PlaylistConfirmations(playlistEditingValues: playlistEditingValues, viewState: viewState))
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
