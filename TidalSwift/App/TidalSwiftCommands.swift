//
//  Contains code from TidalSwift by Melvin Gundlach.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct TidalSwiftCommands: Commands {
	let appModel: TidalSwiftAppModel
	@Environment(\.openURL) private var openURL
	@Environment(\.openWindow) private var openWindow
	@FocusedValue(\.searchFieldFocus) private var searchFieldFocus

	/// The account of the queue, which the Track menu acts on
	private var playingModel: AccountBrowser? {
		appModel.playingBrowser
	}

	private var hasCurrentTrack: Bool {
		playingModel?.hasCurrentTrack ?? false
	}

	@ViewBuilder
	private var audioQualityOptions: some View {
		let tidalModel = appModel.player.ownerAccountID.flatMap { appModel.models[$0] as? TidalAccountModel } ?? appModel.focusedModel(as: TidalAccountModel.self)
		let hasHiResLogin = tidalModel?.loginInfo.loginKinds.contains(.pkce) ?? false
		Text("Low (96 kbps)").tag(AudioQuality.low)
			.disabled(!hasHiResLogin)
		Text("Low (320 kbps)").tag(AudioQuality.medium)
			.disabled(!hasHiResLogin)
		Text("High (Lossless)").tag(AudioQuality.high)
		Text("Max (Hi-Res Lossless)").tag(AudioQuality.max)
			.disabled(!hasHiResLogin)
	}

	var body: some Commands {
		CommandGroup(after: .appInfo) {
			Divider()
			Button("Check for Update Online…") {
				if let url = appModel.checkUpdateURL {
					openURL(url)
				}
			}
		}

		CommandGroup(replacing: .newItem) {
			Menu("New Window") {
				ForEach(appModel.accounts.accounts) { account in
					if appModel.canOpenWindow(for: account.id) {
						Button(account.displayName) {
							appModel.showWindow(for: account.id, using: openWindow)
						}
					} else {
						Toggle(account.displayName, isOn: .constant(account.id == appModel.focusedAccountID))
							.disabled(true)
					}
				}
				if !appModel.accounts.accounts.isEmpty {
					Divider()
				}
				Button("Add Account…") {
					showAccounts(.add)
				}
			}
		}

		CommandMenu("Track") {
			Button("Go to Album", systemImage: "square.stack") {
				playingModel?.goToAlbum()
			}
			.labelStyle(.titleAndIcon)
			.disabled(!hasCurrentTrack)

			Button("Go to Artist", systemImage: "music.mic") {
				playingModel?.goToArtist()
			}
			.labelStyle(.titleAndIcon)
			.disabled(!hasCurrentTrack)

			let editsLibrary = playingModel?.library.isEditable ?? true
			let editsPlaylists = playingModel?.canEditPlaylists ?? true
			if editsLibrary, !(playingModel?.trackIsInLibrary ?? false) {
				Button("Add to Library") {
					playingModel?.addCurrentTrackToLibrary()
				}
				.disabled(!hasCurrentTrack)
			}

			if editsPlaylists {
				Button("Add to Playlist") {
					playingModel?.addCurrentTrackToPlaylist()
				}
				.disabled(!hasCurrentTrack)
			}

			if editsLibrary, !(playingModel?.albumIsInLibrary ?? false) {
				Button("Add Album to Library") {
					playingModel?.addCurrentAlbumToLibrary()
				}
				.disabled(!hasCurrentTrack)
			}

			if editsPlaylists {
				Button("Add Queue to Playlist") {
					playingModel?.addQueueToPlaylist()
				}
				.disabled(!hasCurrentTrack)
			}

			if let playingModel, editsLibrary, playingModel.trackIsInLibrary || playingModel.albumIsInLibrary {
				Divider()
				if playingModel.trackIsInLibrary {
					Button("Remove from Library", role: .destructive) {
						let title = appModel.player.queueInfo.currentItem?.title ?? ""
						playingModel.activeWindow?.playlistEditingValues.removal = RemovalConfirmation(
							title: "Remove “\(title)” from Your Library?",
							actionTitle: "Remove from Library",
							action: playingModel.removeCurrentTrackFromLibrary
						)
					}
				}
				if playingModel.albumIsInLibrary {
					Button("Remove Album from Library", role: .destructive) {
						let title = appModel.player.queueInfo.currentItem?.album?.title ?? ""
						playingModel.activeWindow?.playlistEditingValues.removal = RemovalConfirmation(
							title: "Remove “\(title)” from Your Library?",
							actionTitle: "Remove Album from Library",
							action: playingModel.removeCurrentAlbumFromLibrary
						)
					}
				}
			}
		}

		CommandMenu("Control") {
			Button(appModel.player.playbackInfo.playing ? "Pause" : "Play") {
				appModel.togglePlay()
			}
			.keyboardShortcut(.space, modifiers: [])
			.disabled(!hasCurrentTrack)
			Button("Stop") {
				appModel.stop()
			}
			.keyboardShortcut(".", modifiers: .command)
			.disabled(!hasCurrentTrack)
			Button("Next") {
				appModel.next()
			}
			.keyboardShortcut(.rightArrow, modifiers: .command)
			.disabled(!hasCurrentTrack)
			Button("Previous") {
				appModel.previous()
			}
			.keyboardShortcut(.leftArrow, modifiers: .command)
			.disabled(!hasCurrentTrack)

			Divider()

			Button("Increase Volume") {
				appModel.increaseVolume()
			}
			.keyboardShortcut(.upArrow, modifiers: .command)
			Button("Decrease Volume") {
				appModel.decreaseVolume()
			}
			.keyboardShortcut(.downArrow, modifiers: .command)
			Toggle(
				"Mute",
				isOn: Binding(
					get: { appModel.player.playbackInfo.isMuted },
					set: { _ in appModel.toggleMute() }
				)
			)

			Divider()

			Toggle(
				"Shuffle",
				isOn: Binding(
					get: { appModel.player.playbackInfo.shuffle },
					set: { _ in appModel.toggleShuffle() }
				)
			)

			Picker(
				"Repeat",
				selection: Binding(
					get: { appModel.player.playbackInfo.repeatState },
					set: { appModel.setRepeatState($0) }
				)
			) {
				Text("Off").tag(RepeatState.off)
				Text("All").tag(RepeatState.all)
				Text("Single").tag(RepeatState.single)
			}

			Toggle(
				"Pause After Current Track",
				isOn: Binding(
					get: { appModel.player.playbackInfo.pauseAfter },
					set: { _ in appModel.togglePauseAfterCurrentTrack() }
				)
			)

			Divider()

			Menu("Audio Quality") {
				Picker(
					"Audio Quality",
					selection: Binding(
						get: { appModel.player.nextAudioQuality },
						set: { appModel.setAudioQuality($0) }
					)
				) {
					audioQualityOptions
				}
				.pickerStyle(.inline)
				.labelsHidden()

				Divider()

				Toggle(
					"Prefer Dolby Atmos",
					isOn: Binding(
						get: { appModel.player.preferDolbyAtmos },
						set: { _ in appModel.togglePreferDolbyAtmos() }
					)
				)
			}

			Menu("Downloads") {
				Picker(
					"Download Audio Quality",
					selection: Binding(
						get: { appModel.offlineAudioQuality },
						set: { appModel.setOfflineAudioQuality($0) }
					)
				) {
					audioQualityOptions
				}
				.pickerStyle(.inline)
				.labelsHidden()

				Divider()

				Toggle(
					"Prefer Dolby Atmos",
					isOn: Binding(
						get: { appModel.offlinePreferDolbyAtmos },
						set: { _ in appModel.toggleOfflinePreferDolbyAtmos() }
					)
				)
			}

			Divider()

			Button("Clear Queue") {
				appModel.clearQueue()
			}
			.disabled(appModel.player.queueInfo.queue.isEmpty)
		}

		CommandGroup(after: .newItem) {
			Divider()
			let focusedBrowser = appModel.focusedModel?.browser
			Button("Refresh Library") {
				focusedBrowser?.syncLibrary()
			}
			.keyboardShortcut("r", modifiers: .command)
			.disabled(focusedBrowser == nil)
		}

		#if canImport(AppKit)
		CommandGroup(after: .newItem) {
			Divider()

			let focusedModel = appModel.focusedModel(as: TidalAccountModel.self)
			Button("Show Downloads Folder in Finder") {
				focusedModel?.showDownloadFolder()
			}
			.disabled(focusedModel == nil)
			Button("Change Downloads Folder…") {
				focusedModel?.chooseDownloadFolder()
			}
			.disabled(focusedModel == nil || focusedModel?.offline.isMovingFolder == true)
			Button("Move Downloads Back to Default Folder") {
				if let focusedModel {
					focusedModel.moveDownloads(to: focusedModel.offline.defaultFolder.url)
				}
			}
			.disabled(focusedModel.map { $0.offline.isDefaultFolder || $0.offline.isMovingFolder } ?? true)
		}
		#endif

		CommandMenu("Account") {
			let focusedModel = appModel.focusedModel(as: TidalAccountModel.self)
			Button("Manage Accounts…") {
				showAccounts(appModel.focusedAccountID.map(AccountsSelection.account) ?? appModel.accountsSelection)
			}
			if let focusedModel {
				Divider()
				if focusedModel.loginInfo.loginKinds.count == 1, let kind = focusedModel.loginInfo.loginKinds.first {
					Button("Add \(kind.other.name) Login…") {
						focusedModel.addLogin(kind.other)
					}
				}

				Divider()

				Button("Remove All Downloads…", role: .destructive) {
					focusedModel.confirmsOfflineRemoval = true
				}
				Button("Log Out of \(focusedModel.account?.displayName ?? "Account")…", role: .destructive) {
					focusedModel.confirmsLogout = true
				}
			}
		}

		CommandGroup(after: .textEditing) {
			Button("Find") {
				searchFieldFocus?.wrappedValue = true
			}
			.keyboardShortcut("f", modifiers: .command)
			.disabled(searchFieldFocus == nil)
		}
	}

	private func showAccounts(_ selection: AccountsSelection?) {
		appModel.accountsSelection = selection
		#if os(macOS)
		openWindow(id: AccountsView.windowID)
		#endif
	}
}
