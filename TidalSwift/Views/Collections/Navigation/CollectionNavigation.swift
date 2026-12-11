//
//  CollectionNavigation.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib
#if canImport(AppKit)
import AppKit
#endif

extension EnvironmentValues {
	@Entry var collectionSelection: CollectionSelection? = nil
}

extension Album {
	var collectionKey: String { "album-\(id)" }
}

extension Artist {
	var collectionKey: String { "artist-\(id)" }
}

extension Playlist {
	var collectionKey: String { "playlist-\(uuid)" }
}

extension MixesItem {
	var collectionKey: String { "mix-\(id)" }
}

struct CollectionNavigation {
	let keys: [String?]
	let values: [Any?]
	let openKey: String?
	let open: (Int) -> Void
}

enum CollectionItems {
	case albums([Album])
	case artists([Artist])
	case playlists([Playlist], after: Int = 0)
	case mixes([MixesItem])
	
	func navigation(in viewState: ViewState, from columnID: String?) -> CollectionNavigation {
		func open(_ target: ViewState.NavigationTarget) {
			viewState.navigate(to: [target], from: columnID, scrollsToTarget: false)
		}
		let stack = viewState.stack
		switch self {
		case .albums(let albums):
			let openIds = Set(stack.compactMap { $0.viewType == .album ? $0.album?.id : nil })
			return CollectionNavigation(
				keys: albums.map { $0.streamReady ?? false ? $0.collectionKey : nil },
				values: albums,
				openKey: albums.first { openIds.contains($0.id) }?.collectionKey,
				open: { open(.album(id: albums[$0].id, album: albums[$0])) }
			)
		case .artists(let artists):
			let openIds = Set(stack.compactMap { $0.viewType == .artist ? $0.artist?.id : nil })
			return CollectionNavigation(
				keys: artists.map(\.collectionKey),
				values: artists,
				openKey: artists.first { openIds.contains($0.id) }?.collectionKey,
				open: { open(.artist(id: artists[$0].id, artist: artists[$0])) }
			)
		case .playlists(let playlists, let folderCount):
			let openUuids = Set(stack.compactMap { $0.viewType == .playlist ? $0.playlist?.uuid : nil })
			let none = [String?](repeating: nil, count: folderCount)
			return CollectionNavigation(
				keys: none + playlists.map(\.collectionKey),
				values: none + playlists,
				openKey: playlists.first { openUuids.contains($0.uuid) }?.collectionKey,
				open: { open(.playlist(uuid: playlists[$0 - folderCount].uuid, playlist: playlists[$0 - folderCount])) }
			)
		case .mixes(let mixes):
			let openIds = Set(stack.compactMap { $0.viewType == .mix ? $0.mix?.id : nil })
			return CollectionNavigation(
				keys: mixes.map(\.collectionKey),
				values: mixes,
				openKey: mixes.first { openIds.contains($0.id) }?.collectionKey,
				open: { open(.mix(mixes[$0])) }
			)
		}
	}
}

@Observable
final class CollectionSelection {
	private(set) var selectedKeys: Set<String> = []
	@ObservationIgnored private(set) var cursor: String?
	@ObservationIgnored private var anchor: String?
	@ObservationIgnored var keys: [String?] = []
	@ObservationIgnored var values: [Any?] = []
	private(set) var focusRequest = 0
	private(set) var revealRequest: RevealRequest?
	
	struct RevealRequest: Equatable {
		let key: String
		let token = UUID()
	}
	
	init() {
		#if canImport(AppKit)
		ClickModifiers.startRecording()
		#endif
	}
	
	func contains(_ key: String) -> Bool {
		selectedKeys.contains(key)
	}
	
	func batch<Value>(of type: Value.Type, including key: String) -> [Value]? {
		guard selectedKeys.count > 1, selectedKeys.contains(key) else { return nil }
		return zip(keys, values).compactMap { key, value in
			guard let key, selectedKeys.contains(key) else { return nil }
			return value as? Value
		}
	}
	
	func follow(openKey: String?) {
		cursor = openKey
		anchor = openKey
		selectedKeys = openKey.map { [$0] } ?? []
	}
	
	enum Click {
		case open(scrollsToTarget: Bool)
		case select
	}
	
	func click(_ key: String) -> Click {
		focusRequest += 1
		let modifiers = EventModifiers.ofCurrentEvent
		if modifiers.contains(.command) {
			if selectedKeys.contains(key) {
				selectedKeys.remove(key)
			} else {
				selectedKeys.insert(key)
			}
			cursor = key
			anchor = key
			return .select
		}
		let extendsRange = modifiers.contains(.shift)
		select(key, extendingRange: extendsRange)
		return .open(scrollsToTarget: !extendsRange && !modifiers.contains(.option))
	}
	
	func move(by offset: Int, extendingRange: Bool) -> Int? {
		guard offset != 0 else { return nil }
		var index: Int
		if let cursor, let start = keys.firstIndex(of: cursor) {
			index = start + offset
			while keys.indices.contains(index), keys[index] == nil {
				index += offset
			}
			if index >= keys.count, offset > 1, let last = keys.lastIndex(where: { $0 != nil }), last / offset > start / offset {
				index = last
			}
		} else if let first = keys.firstIndex(where: { $0 != nil }) {
			index = first
		} else {
			return nil
		}
		guard keys.indices.contains(index), let key = keys[index] else { return nil }
		select(key, extendingRange: extendingRange)
		revealRequest = RevealRequest(key: key)
		return index
	}
	
	private func select(_ key: String, extendingRange: Bool) {
		cursor = key
		if extendingRange, let anchor, let from = keys.firstIndex(of: anchor), let to = keys.firstIndex(of: key) {
			selectedKeys = Set(keys[min(from, to)...max(from, to)].compactMap { $0 })
		} else {
			anchor = key
			selectedKeys = [key]
		}
	}
}

enum CollectionLayout {
	case grid(columns: Int)
	case row
	case list
}

extension View {
	@ViewBuilder
	func collectionNavigation(
		_ navigation: CollectionNavigation?,
		selection: CollectionSelection,
		layout: CollectionLayout
	) -> some View {
		if let navigation {
			modifier(CollectionKeyboardNavigation(selection: selection, navigation: navigation, layout: layout))
		} else {
			self
		}
	}
}

private struct CollectionKeyboardNavigation: ViewModifier {
	let selection: CollectionSelection
	let navigation: CollectionNavigation
	let layout: CollectionLayout
	
	@FocusState private var isFocused: Bool
	
	func body(content: Content) -> some View {
		ScrollViewReader { proxy in
			content
				.environment(\.collectionSelection, selection)
				.focusable()
				.focusEffectDisabled()
				.focused($isFocused)
				.onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
					move(press)
				}
				.onChange(of: navigation.keys, initial: true) { _, keys in
					selection.keys = keys
					selection.values = navigation.values
				}
				.onChange(of: navigation.openKey, initial: true) { _, openKey in
					if openKey != selection.cursor {
						selection.follow(openKey: openKey)
					}
				}
				.onChange(of: selection.focusRequest) {
					isFocused = true
				}
				.onChange(of: selection.revealRequest) { _, request in
					guard let request else { return }
					withAnimation(Selection.scrollAnimation) {
						proxy.scrollTo(request.key)
					}
				}
		}
	}
	
	private func move(_ press: KeyPress) -> KeyPress.Result {
		guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
		let offset: Int
		switch (press.key, layout) {
		case (.leftArrow, .grid), (.leftArrow, .row):
			offset = -1
		case (.rightArrow, .grid), (.rightArrow, .row):
			offset = 1
		case (.upArrow, .grid(let columns)):
			offset = -columns
		case (.downArrow, .grid(let columns)):
			offset = columns
		case (.upArrow, .list):
			offset = -1
		case (.downArrow, .list):
			offset = 1
		default:
			return .ignored
		}
		if let index = selection.move(by: offset, extendingRange: press.modifiers.contains(.shift)) {
			navigation.open(index)
		}
		return .handled
	}
}

#if canImport(AppKit)
private enum ClickModifiers {
	private(set) static var flags: NSEvent.ModifierFlags = []
	private static var monitor: Any?
	
	static func startRecording() {
		guard monitor == nil else { return }
		monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
			MainActor.assumeIsolated {
				flags = event.modifierFlags
			}
			return event
		}
	}
}
#endif

private extension EventModifiers {
	static var ofCurrentEvent: EventModifiers {
		#if canImport(AppKit)
		let flags = ClickModifiers.flags
		var modifiers: EventModifiers = []
		if flags.contains(.shift) {
			modifiers.insert(.shift)
		}
		if flags.contains(.command) {
			modifiers.insert(.command)
		}
		if flags.contains(.option) {
			modifiers.insert(.option)
		}
		return modifiers
		#else
		return []
		#endif
	}
}
