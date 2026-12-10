//
//  RemovalButton.swift
//  TidalSwift
//

import SwiftUI

/// A menu item that removes something, like from the library: red, as the destructive role alone hardly shows on macOS,
/// and asking first in the alert `PlaylistConfirmations` shows
struct RemovalButton: View {
	private let confirmation: RemovalConfirmation
	private let systemImage: String
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	
	/// - Parameters:
	///   - title: Of the item, and of the alert's red button
	///   - systemImage: The item's icon
	///   - question: The alert's title
	init(
		_ title: String,
		systemImage: String,
		confirming question: String,
		message: String? = nil,
		action: @escaping () -> Void
	) {
		confirmation = RemovalConfirmation(title: question, message: message, actionTitle: title, action: action)
		self.systemImage = systemImage
	}
	
	var body: some View {
		Button(role: .destructive) {
			playlistEditingValues.removal = confirmation
		} label: {
			DestructiveLabel(confirmation.actionTitle, systemImage: systemImage)
		}
	}
}

/// The label of a menu item that removes or deletes something. macOS menus drop the text's colour, but keep the colours
/// of an icon drawn in palette rendering, so the icon carries the red.
struct DestructiveLabel: View {
	let title: String
	let systemImage: String
	
	init(_ title: String, systemImage: String) {
		self.title = title
		self.systemImage = systemImage
	}
	
	var body: some View {
		Label {
			Text(title)
				.foregroundStyle(.red)
		} icon: {
			Image(systemName: systemImage)
				.symbolRenderingMode(.palette)
				.foregroundStyle(.red)
		}
		// macOS menus show only the title otherwise
		.labelStyle(.titleAndIcon)
	}
}
