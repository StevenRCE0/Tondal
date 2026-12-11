//
//  RemovalButton.swift
//  TidalSwift
//

import SwiftUI

struct RemovalButton: View {
	private let confirmation: RemovalConfirmation
	private let systemImage: String
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	
	init(
		_ title: String,
		systemImage: String = "trash",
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
		.labelStyle(.titleAndIcon)
	}
}
