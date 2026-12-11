//
//  GridItemStyle.swift
//  TidalSwift
//

import SwiftUI

@propertyWrapper
struct GridItemWidth: DynamicProperty {
	@AppStorage("GridItemSize") private var setting: Double = 170
	@Environment(\.gridItemSize) private var fillSize
	
	var wrappedValue: CGFloat {
		fillSize ?? CGFloat(setting)
	}
}

extension View {
	func selectableGridItem(
		key: String,
		isOpen: Bool,
		isEnabled: Bool = true,
		open: @escaping (_ scrollsToTarget: Bool) -> Void,
		play: @escaping () -> Void
	) -> some View {
		modifier(SelectableGridItem(key: key, isOpen: isOpen, isEnabled: isEnabled, open: open, play: play))
	}
}

private struct SelectableGridItem: ViewModifier {
	let key: String
	let isOpen: Bool
	let isEnabled: Bool
	let open: (_ scrollsToTarget: Bool) -> Void
	let play: () -> Void
	
	@Environment(\.collectionSelection) private var selection
	
	func body(content: Content) -> some View {
		let isHighlighted = selection.map { $0.contains(key) } ?? isOpen
		let shape = RoundedRectangle(cornerRadius: Tile.cornerRadius, style: .continuous)
		content
			.padding(Tile.padding)
			.background(shape.fill(isHighlighted ? Selection.fill : .clear))
			.overlay(shape.strokeBorder(isHighlighted ? Selection.stroke : .clear, lineWidth: Selection.strokeWidth))
			.id(key)
			.onTapGesture(count: 2, perform: play)
			.onTapGesture(count: 1, perform: click)
			.accessibilityElement(children: .combine)
			.accessibilityAddTraits(.isButton)
			.accessibilityAction(.default) { open(true) }
			.accessibilityAction(named: "Play", play)
	}
	
	private func click() {
		guard isEnabled else { return }
		switch selection?.click(key) ?? .open(scrollsToTarget: true) {
		case .open(let scrollsToTarget):
			open(scrollsToTarget)
		case .select:
			break
		}
	}
}

struct GridArtwork: View {
	let url: URL?
	let title: String
	let size: CGFloat
	var contentMode: ContentMode = .fill
	var placeholderLineLimit = 2
	
	var body: some View {
		if let url {
			AsyncImage(url: url, maxPixelSize: 320)
				.aspectRatio(contentMode: contentMode)
				.frame(width: size, height: size)
				.contentShape(Rectangle())
				.clipped()
				.cornerRadius(Artwork.cornerRadius)
				.accessibilityHidden(true)
		} else {
			Rectangle()
				.fill(.black)
				.frame(width: size, height: size)
				.cornerRadius(Artwork.cornerRadius)
				.overlay {
					Text(title)
						.foregroundStyle(.white)
						.multilineTextAlignment(.center)
						.lineLimit(placeholderLineLimit)
				}
		}
	}
}
