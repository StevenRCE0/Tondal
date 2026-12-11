//
//  PlayerBarLayout.swift
//  TidalSwift
//

import SwiftUI

struct PlayerBarLayout: Layout {
	var spacing: CGFloat
	var maxCenterWidth: CGFloat
	
	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
		let ideal = subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width } + spacing * CGFloat(max(subviews.count - 1, 0))
		return CGSize(width: proposal.width ?? ideal, height: proposal.height ?? height)
	}
	
	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		guard subviews.count == 3 else { return }
		let leading = subviews[0].sizeThatFits(.unspecified).width
		let trailing = subviews[2].sizeThatFits(.unspecified).width
		let lowest = bounds.minX + leading + spacing
		let highest = bounds.maxX - trailing - spacing
		let center = max(0, min(maxCenterWidth, highest - lowest))
		let centerMinX = min(max(bounds.midX - center / 2, lowest), highest - center)
		
		subviews[0].place(
			at: CGPoint(x: bounds.minX, y: bounds.midY),
			anchor: .leading,
			proposal: ProposedViewSize(width: max(0, centerMinX - spacing - bounds.minX), height: bounds.height)
		)
		subviews[1].place(
			at: CGPoint(x: centerMinX, y: bounds.midY),
			anchor: .leading,
			proposal: ProposedViewSize(width: center, height: bounds.height)
		)
		subviews[2].place(
			at: CGPoint(x: bounds.maxX, y: bounds.midY),
			anchor: .trailing,
			proposal: ProposedViewSize(width: max(0, bounds.maxX - (centerMinX + center + spacing)), height: bounds.height)
		)
	}
}
