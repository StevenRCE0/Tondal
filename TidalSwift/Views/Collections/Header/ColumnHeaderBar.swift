//
//  ColumnHeaderBar.swift
//  TidalSwift
//

import SwiftUI

struct ColumnHeaderBar<TitleContent: View, SubtitleContent: View, TrailingContent: View>: View {
	@ViewBuilder let titleContent: () -> TitleContent
	@ViewBuilder let subtitleContent: () -> SubtitleContent
	@ViewBuilder let trailingContent: () -> TrailingContent
	
	@Environment(\.isFirstColumn) private var isFirstColumn
	@Environment(\.leadingTitlebarControlsEnd) private var titlebarControlsEnd
	
	private var headerLeadingPadding: CGFloat {
		HeaderTitleStack<EmptyView, EmptyView>.leadingPadding(isFirstColumn: isFirstColumn, titlebarControlsEnd: titlebarControlsEnd)
	}
	
	private var solidBackground: Color {
		#if canImport(AppKit)
		Color(nsColor: .windowBackgroundColor)
		#else
		Color(.systemBackground)
		#endif
	}
	
	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: Header.spacing) {
				HeaderTitleStack {
					titleContent()
				} subtitle: {
					subtitleContent()
				}
				.frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
				
				HStack(spacing: Header.spacing) {
					trailingContent()
				}
				.foregroundStyle(.secondary)
			}
			.padding(.leading, headerLeadingPadding)
			.padding(.trailing, Column.contentInset)
			.frame(height: Column.headerHeight)
			.background(solidBackground)
			
			Divider()
		}
	}
}

struct HeaderMoreMenu<Content: View>: View {
	var showsIcon = true
	@ViewBuilder let content: () -> Content
	
	var body: some View {
		Menu {
			content()
		} label: {
			Group {
				if showsIcon {
					Label("More", systemImage: "ellipsis.circle")
				} else {
					Text("More")
				}
			}
			.font(.system(size: 12))
			.foregroundStyle(.secondary)
			.lineLimit(1)
			.fixedSize(horizontal: true, vertical: false)
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize(horizontal: true, vertical: false)
		.help("More actions")
	}
}

struct ColumnSubtitleText: View {
	let text: String?
	
	var body: some View {
		if let text, !text.isEmpty {
			Text(text)
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.lineLimit(1)
		}
	}
}

extension ColumnHeaderBar where TitleContent == CollectionTitleText, SubtitleContent == ColumnSubtitleText, TrailingContent == EmptyView {
	init(title: String, subtitle: String? = nil) {
		self.titleContent = {
			CollectionTitleText(title: title)
		}
		self.subtitleContent = {
			ColumnSubtitleText(text: subtitle)
		}
		self.trailingContent = { EmptyView() }
	}
}

extension ColumnHeaderBar where TitleContent == CollectionTitleText, SubtitleContent == ColumnSubtitleText {
	init(
		title: String,
		subtitle: String? = nil,
		@ViewBuilder trailingContent: @escaping () -> TrailingContent
	) {
		self.titleContent = {
			CollectionTitleText(title: title)
		}
		self.subtitleContent = {
			ColumnSubtitleText(text: subtitle)
		}
		self.trailingContent = trailingContent
	}
}

extension ColumnHeaderBar where TitleContent == CollectionTitleText {
	init(
		title: String,
		@ViewBuilder subtitleContent: @escaping () -> SubtitleContent,
		@ViewBuilder trailingContent: @escaping () -> TrailingContent
	) {
		self.titleContent = {
			CollectionTitleText(title: title)
		}
		self.subtitleContent = subtitleContent
		self.trailingContent = trailingContent
	}
}

struct CollectionTitleText: View {
	let title: String
	var summaryDescription: String = ""
	
	var body: some View {
		ViewThatFits(in: .horizontal) {
			text(size: 20)
				.lineLimit(1)
			ViewThatFits(in: .vertical) {
				wrapped(size: 17)
				wrapped(size: 15)
				wrapped(size: 14)
				wrapped(size: 13)
				wrapped(size: 12)
				text(size: 11)
			}
		}
		.truncationMode(.tail)
		.help(summaryDescription.isEmpty ? title : "\(title) \(summaryDescription)")
	}
	
	private func wrapped(size: CGFloat) -> some View {
		text(size: size)
			.fixedSize(horizontal: false, vertical: true)
	}
	
	private func text(size: CGFloat) -> Text {
		let titleText = Text(title)
			.font(.serifHeading(size: size, weight: .semibold))
			.foregroundStyle(.primary)
		guard !summaryDescription.isEmpty else {
			return titleText
		}
		return titleText
			+ Text(" \(summaryDescription)")
			.font(.system(size: size * 0.8, weight: .regular))
			.foregroundStyle(.secondary)
	}
}

extension View {
	func columnContentPadding(horizontal: Bool = true) -> some View {
		self
			.padding(.horizontal, horizontal ? Column.contentInset : 0)
			.padding(.vertical, Column.contentInset)
	}
}

extension EnvironmentValues {
	@Entry var leadingTitlebarControlsEnd: CGFloat = 0
}

struct HeaderTitleStack<Title: View, Subtitle: View>: View {
	static func leadingPadding(isFirstColumn: Bool, titlebarControlsEnd: CGFloat) -> CGFloat {
		if isFirstColumn && titlebarControlsEnd > 0 {
			return titlebarControlsEnd + Column.contentInset
		}
		return Column.contentInset
	}
	
	private static var verticalPadding: CGFloat { 4 }
	private static var subtitleLift: CGFloat { 4 }
	private static var spacing: CGFloat { 0 }
	
	@ViewBuilder let title: () -> Title
	@ViewBuilder let subtitle: () -> Subtitle
	
	@State private var subtitleHeight: CGFloat = 0
	
	var body: some View {
		VStack(alignment: .leading, spacing: subtitleHeight > 0 ? Self.spacing : 0) {
			HStack(spacing: Header.itemSpacing) {
				title()
			}
			.frame(maxHeight: titleHeight, alignment: .leading)
			VStack(alignment: .leading, spacing: 0) {
				subtitle()
			}
			.onGeometryChange(for: CGFloat.self) { proxy in
				proxy.size.height.rounded()
			} action: { height in
				subtitleHeight = height
			}
		}
		.padding(.top, Self.verticalPadding)
		.padding(.bottom, bottomPadding)
	}
	
	private var hasSubtitle: Bool {
		subtitleHeight > 0
	}
	
	private var bottomPadding: CGFloat {
		hasSubtitle ? Self.verticalPadding + Self.subtitleLift : Self.verticalPadding
	}
	
	private var titleHeight: CGFloat {
		let gap = hasSubtitle ? Self.spacing : 0
		return Column.headerHeight - Self.verticalPadding - bottomPadding - subtitleHeight - gap
	}
}
