//
//  MetadataItem.swift
//  TidalSwift
//

import SwiftUI

struct MetadataItem: View {
	let label: String
	let value: String
	var alignment: HorizontalAlignment = .leading
	
	var body: some View {
		VStack(alignment: alignment, spacing: Metadata.lineSpacing) {
			Text(label)
				.font(.system(size: 11))
				.foregroundStyle(.secondary)
			Text(value)
				.font(.system(size: 12))
		}
	}
}
