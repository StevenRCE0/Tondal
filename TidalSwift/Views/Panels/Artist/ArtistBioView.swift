//
//  ArtistBio.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 06.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import OSLog

private let logger = Logger(category: "ArtistBioView")

struct ArtistBioView: View {
	let service: any StreamingService
	
	@State var artist: MediaArtist
	var embedded: Bool = false
	@State private var bio: MediaArtistBio?
	@State private var loadingState: LoadingState = .loading
	
	init(service: any StreamingService, artist: MediaArtist, embedded: Bool = false) {
		self.service = service
		self._artist = State(initialValue: artist)
		self.embedded = embedded
	}
	
	var body: some View {
		Group {
			if embedded {
				bioContent
					.frame(maxWidth: .infinity, alignment: .leading)
			} else {
				ScrollView {
					VStack(alignment: .leading) {
						HStack {
							Text(artist.name)
								.font(.title)
								.padding(.bottom)
							Spacer(minLength: 0)
						}
						bioContent
					}
					.padding()
				}
			}
		}
		.loadingTask(id: artist.id) {
			let t = try? await service.artistBio(artist.id)
			if let t {
				bio = t
				loadingState = .successful
			} else {
				loadingState = .error
			}
		}
	}
	
	@ViewBuilder
	private var bioContent: some View {
		VStack(alignment: .leading) {
			if let bio = bio {
				Group {
					Text(bio.text)
					Text("")
					Text([bio.source, bio.lastUpdated.map { "Last Updated: \($0.formatted(date: .abbreviated, time: .omitted))" }].compactMap(\.self).joined(separator: " – "))
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
				}
				.contextMenu {
					Button {
						logger.debug("Copy Artist Bio")
						Pasteboard.copy(string: bio.text)
					} label: {
						Text("Copy")
					}
				}
			} else if loadingState != .loading {
				Text("No Bio available")
					.foregroundStyle(.secondary)
				Spacer(minLength: 0)
			}
		}
	}
}
