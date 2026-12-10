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
	/// The selection of the collection an item is in, which highlights it. Nil outside a collection the arrow keys move through.
	@Entry var collectionSelection: CollectionSelection? = nil
}

extension Album {
	/// Its item's key in a collection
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

/// What the arrow keys move through in a collection, and how they open it
struct CollectionNavigation {
	/// Of the items in their order on screen. Nil for items that can't be selected, which the arrow keys pass over.
	let keys: [String?]
	/// The items, in the same order, which a context menu acts on when several are selected
	let values: [Any?]
	/// Of the item open in the next column, which is selected unless the user selected others
	let openKey: String?
	/// Opens the item at an index in place, without scrolling the columns
	let open: (Int) -> Void
}

extension CollectionNavigation {
	static func albums(_ albums: [Album], in viewState: ViewState, from columnID: String?) -> CollectionNavigation {
		let openIds = Set(viewState.stack.compactMap { $0.viewType == .album ? $0.album?.id : nil })
		return CollectionNavigation(
			keys: albums.map { $0.streamReady ?? false ? $0.collectionKey : nil },
			values: albums,
			openKey: albums.first { openIds.contains($0.id) }?.collectionKey,
			open: { index in
				let album = albums[index]
				viewState.navigate(to: [.album(id: album.id, album: album)], from: columnID, scrollsToTarget: false)
			}
		)
	}
	
	static func artists(_ artists: [Artist], in viewState: ViewState, from columnID: String?) -> CollectionNavigation {
		let openIds = Set(viewState.stack.compactMap { $0.viewType == .artist ? $0.artist?.id : nil })
		return CollectionNavigation(
			keys: artists.map(\.collectionKey),
			values: artists,
			openKey: artists.first { openIds.contains($0.id) }?.collectionKey,
			open: { index in
				let artist = artists[index]
				viewState.navigate(to: [.artist(id: artist.id, artist: artist)], from: columnID, scrollsToTarget: false)
			}
		)
	}
	
	/// - Parameter folderCount: Of the folders shown before the playlists, which the arrow keys pass over
	static func playlists(
		_ playlists: [Playlist],
		after folderCount: Int = 0,
		in viewState: ViewState,
		from columnID: String?
	) -> CollectionNavigation {
		let openUuids = Set(viewState.stack.compactMap { $0.viewType == .playlist ? $0.playlist?.uuid : nil })
		return CollectionNavigation(
			keys: Array(repeating: nil, count: folderCount) + playlists.map(\.collectionKey),
			values: Array(repeating: nil, count: folderCount) + playlists,
			openKey: playlists.first { openUuids.contains($0.uuid) }?.collectionKey,
			open: { index in
				let playlist = playlists[index - folderCount]
				viewState.navigate(
					to: [.playlist(uuid: playlist.uuid, playlist: playlist)],
					from: columnID,
					scrollsToTarget: false
				)
			}
		)
	}
	
	static func mixes(_ mixes: [MixesItem], in viewState: ViewState, from columnID: String?) -> CollectionNavigation {
		let openIds = Set(viewState.stack.compactMap { $0.viewType == .mix ? $0.mix?.id : nil })
		return CollectionNavigation(
			keys: mixes.map(\.collectionKey),
			values: mixes,
			openKey: mixes.first { openIds.contains($0.id) }?.collectionKey,
			open: { index in
				viewState.navigate(to: [.mix(mixes[index])], from: columnID, scrollsToTarget: false)
			}
		)
	}
}

/// The selected items of a collection, which clicks, the arrow keys, Shift and Command change as in Finder.
///
/// A click or an arrow key selects one item and opens it, and only a plain click scrolls the columns to it.
/// With Shift, the items from where the selection started up to it are selected too. A click with Option selects it alone,
/// like an arrow key. A click with Command adds an item to the selection or removes it, without opening it.
@Observable
final class CollectionSelection {
	private(set) var selectedKeys: Set<String> = []
	/// Where the arrow keys move from: the item last opened or clicked
	@ObservationIgnored private(set) var cursor: String?
	/// Where a range selected with Shift starts
	@ObservationIgnored private var anchor: String?
	/// Of the items in their order, as the collection last showed them
	@ObservationIgnored var keys: [String?] = []
	/// The items, in the same order
	@ObservationIgnored var values: [Any?] = []
	/// Asks the collection to take the keyboard focus, which a click gives it
	private(set) var focusRequest = 0
	/// Asks the collection to scroll to the item the arrow keys moved to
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
	
	/// The selected items in their order, when the item is one of several selected, which its context menu then acts on
	func batch<Value>(of type: Value.Type, including key: String) -> [Value]? {
		guard selectedKeys.count > 1, selectedKeys.contains(key) else { return nil }
		return zip(keys, values).compactMap { key, value in
			guard let key, selectedKeys.contains(key) else { return nil }
			return value as? Value
		}
	}
	
	/// Selects only the open item, after another column opened or closed it
	func follow(openKey: String?) {
		cursor = openKey
		anchor = openKey
		selectedKeys = openKey.map { [$0] } ?? []
	}
	
	/// What a click on an item does
	enum Click {
		/// Opens the item, scrolling the columns to it unless it extended the selection or was clicked with Option
		case open(scrollsToTarget: Bool)
		/// Only changes the selection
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
		// Option opens it alone in place, as the arrow keys do
		return .open(scrollsToTarget: !extendsRange && !modifiers.contains(.option))
	}
	
	/// Moves to the item `offset` places away, passing over the items that can't be selected.
	/// Down by a row from a row before the last, which is shorter, it moves to the last item.
	/// Nothing selected yet, it moves to the first item.
	/// - Returns: Where it moved, nil at the edge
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

/// How a collection's items are laid out, which says where the arrow keys go
enum CollectionLayout {
	/// Rows of this many items: left and right go to the item beside, up and down to the row above or below
	case grid(columns: Int)
	/// A single row, which left and right move along
	case row
	/// A single column, which up and down move along
	case list
}

extension View {
	/// The arrow keys move through the collection once one of its items was clicked, opening each in place,
	/// and the collection scrolls to show it. Its items read the selection from `collectionSelection` to highlight themselves,
	/// and give themselves their key with `.id(_:)`, which the collection scrolls to.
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
					// The item the arrow keys or a click moved to keeps the selection once it has opened
					if openKey != selection.cursor {
						selection.follow(openKey: openKey)
					}
				}
				.onChange(of: selection.focusRequest) {
					isFocused = true
				}
				.onChange(of: selection.revealRequest) { _, request in
					guard let request else { return }
					withAnimation(.easeOut(duration: 0.15)) {
						proxy.scrollTo(request.key)
					}
				}
		}
	}
	
	private func move(_ press: KeyPress) -> KeyPress.Result {
		// With Command or Option, they're the menus' shortcuts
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
/// The modifier keys held when the mouse button last went down. A tap's action runs once the click has been handled,
/// by when the keys may have been let go, so neither the current event nor the keys held then still have them.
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
	/// The modifier keys held for the click being handled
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
