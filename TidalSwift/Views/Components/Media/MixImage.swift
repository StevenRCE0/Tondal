import SwiftUI

struct MixImage: View {
	let mix: MediaMix
	let highResolutionImages: Bool
	
	private let lowResolution: Int = 160
	private let highResolution: Int = 480
	
	var body: some View {
		if let imageUrl = mix.artwork?.bestURL(for: highResolutionImages ? highResolution : lowResolution) {
			AsyncImage(url: imageUrl, maxPixelSize: highResolutionImages ? highResolution : lowResolution)
		} else {
			Rectangle()
		}
	}
}
