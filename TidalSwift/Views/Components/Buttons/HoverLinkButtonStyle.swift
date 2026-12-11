//
//  HoverLinkButtonStyle.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 22.10.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI

extension ButtonStyle where Self == HoverLinkButtonStyle {
	static var hoverLink: HoverLinkButtonStyle { .init() }
	static var hoverUnderline: HoverLinkButtonStyle { .init(tintsAsLink: false) }
}

struct HoverLinkButtonStyle: ButtonStyle {
	var tintsAsLink = true

	func makeBody(configuration: Configuration) -> some View {
		HoverLinkLabel(configuration: configuration, tintsAsLink: tintsAsLink)
	}
}

private struct HoverLinkLabel: View {
	let configuration: ButtonStyleConfiguration
	let tintsAsLink: Bool
	
	@State private var isHovered = false
	
	var body: some View {
		tinted(configuration.label)
			.underline(isHovered)
			.opacity(configuration.isPressed ? 0.7 : 1)
			.contentShape(Rectangle())
			.onHover { hovering in
				isHovered = hovering
				#if canImport(AppKit)
				if hovering {
					NSCursor.pointingHand.push()
				} else {
					NSCursor.pop()
				}
				#endif
			}
	}

	@ViewBuilder
	private func tinted(_ label: ButtonStyleConfiguration.Label) -> some View {
		if tintsAsLink {
			label.foregroundStyle(.link)
		} else {
			label
		}
	}
}
