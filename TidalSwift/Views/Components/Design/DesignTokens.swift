//
//  DesignTokens.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI

private let unit: CGFloat = 2

private enum Tone {
	static let faint = 0.06
	static let subtle = 0.08
	static let soft = 0.12
	static let tint = 0.18
	static let medium = 0.36
	static let strong = 0.45
	static let bold = 0.6
}

private enum Pace {
	static let quick = 0.12
	static let standard = 0.2
	static let slow = 0.35
}

enum Artwork {
	static let cornerRadius = unit
	static let placeholder = Color.primary.opacity(Tone.subtle)
	static let scrim = Color.black.opacity(Tone.strong)
	static let border = Color.primary.opacity(Tone.soft)
}

enum Selection {
	static let fill = Color.accentColor.opacity(Tone.soft)
	static let stroke = Color.accentColor.opacity(Tone.strong)
	static let strokeWidth: CGFloat = 1.5
	static let scrollAnimation = Animation.easeOut(duration: Pace.quick)
}

enum Hover {
	static let fill = Color.primary.opacity(Tone.faint)
	static let activeFill = Color.primary.opacity(Tone.subtle)
	static let animation = Animation.easeOut(duration: Pace.quick)
}

enum Expansion {
    static let animation = Animation.smooth(duration: Pace.slow)
}

enum Inline {
	static let spacing = unit * 2
}

enum Metadata {
	static let lineSpacing = unit
	static let fieldSpacing = unit * 2
}

enum Column {
	static let headerHeight: CGFloat = 72
	static let contentInset = unit * 8
	static let animation = Animation.easeInOut(duration: Pace.standard)
	static let collapseAnimation = Animation.smooth(duration: Pace.slow)
}

enum Header {
	static let spacing = unit * 6
	static let itemSpacing = unit * 4
	static let controlPadding = unit * 2
	static let filterColumnSpacing = unit * 12
}

enum Filter {
	static let sectionSpacing = unit * 5
	static let itemSpacing = unit * 4
	static let optionSpacing = unit * 3
}

enum Chip {
	static let cornerRadius = unit * 3
	static let horizontalPadding: CGFloat = 9
	static let verticalPadding = unit * 2
	static let fill = Color.primary.opacity(Tone.faint)
	static let selectedFill = Color.accentColor.opacity(Tone.tint)
	static let selectedStroke = Color.accentColor.opacity(Tone.bold)
}

enum Tile {
	static let padding = unit * 3
	static let cornerRadius = unit * 3
	static let captionSpacing = unit * 3
	static let textInset = unit * 4
	static let rowInset = unit * 5
}

enum ListRow {
	static let spacing = unit * 5
	static let iconSpacing = unit * 4
	static let horizontalPadding = unit * 4
	static let verticalPadding = unit * 3
	static let columnGap = unit * 3
	static let cornerRadius = unit * 3
	static let listSpacing = unit
}

enum Sidebar {
	static let spacing = unit * 3
	static let horizontalPadding = unit * 6
	static let verticalPadding = unit * 2
}

enum Panel {
	static let sectionSpacing = unit * 8
	static let contentSpacing = unit * 6
	static let actionSpacing = unit * 6
	static let groupSpacing = unit * 5
	static let itemSpacing = unit * 4
	static let statePadding = unit * 12
	static let scrollAnimation = Animation.smooth(duration: Pace.slow)
}

enum Popover {
	static let padding = unit * 8
	static let columnSpacing = unit * 8
	static let contentSpacing = unit * 6
	static let indent = unit * 6
	static let sectionSpacing = unit * 5
	static let itemSpacing = unit * 4
}

enum Sheet {
	static let sectionSpacing = unit * 8
	static let contentSpacing = unit * 6
	static let itemSpacing = unit * 4
	static let fieldSpacing = unit * 3
	static let cornerRadius = unit * 4
}

enum PlayerBar {
	static let horizontalPadding = unit * 8
	static let verticalPadding = unit * 4
	static let sectionSpacing = unit * 8
	static let groupSpacing = unit * 5
	static let buttonSpacing = unit * 4
	static let cardMaxWidth: CGFloat = 520
	static let controlSpacing = unit
	static let controlPadding = unit * 4
	static let controlInset = unit
	static let controlCornerRadius = unit * 3
	static let controlBorder = Color.primary.opacity(Tone.soft)
	static let coverSpacing = unit * 3
	static let infoPadding = unit * 4
	static let progressTrack = Color.primary.opacity(Tone.subtle)
	static let progressFill = Color.primary.opacity(Tone.strong)
	static let loadingAnimation = Animation.easeInOut(duration: Pace.standard)
}

enum FormatSwatch {
	static let fillOpacity = Tone.tint
	static let legendOpacity = Tone.medium
	static let strokeOpacity = Tone.bold
}
