//
//  MixImage.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct MixImage: View {
	let mix: MixesItem
	let highResolutionImages: Bool
	
	private let lowResolution: Int = 160
	private let highResolution: Int = 480
	
	var body: some View {
		if let imageUrl = mix.imageUrl(resolution: highResolutionImages ? highResolution : lowResolution) {
			AsyncImage(url: imageUrl, maxPixelSize: highResolutionImages ? highResolution : lowResolution)
		} else {
			Rectangle()
		}
	}
}
