//
//  ArtistBio.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 06.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "ArtistBioView")

struct ArtistBioView: View {
	let session: Session
	
	@State var artist: Artist
	/// Inside another view, without a scroll view, title or padding of its own
	var embedded: Bool = false
	@State private var bio: ArtistBio?
	@State private var loadingState: LoadingState = .loading
	
	init(session: Session, artist: Artist, embedded: Bool = false) {
		self.session = session
		self._artist = State(initialValue: artist)
		self.embedded = embedded
	}
	
	var body: some View {
		Group {
			if embedded {
				// A scroll view centers content narrower than itself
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
		.task(id: artist.id) {
			let t = await artist.bio(session: session)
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
					Text("\(bio.source) – Last Updated: \(bio.lastUpdatedString)")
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
			} else if loadingState == .loading {
				FullscreenLoadingSpinner(.loading)
			} else {
				Text("No Bio available")
					.foregroundStyle(.secondary)
				Spacer(minLength: 0)
			}
		}
	}
}
