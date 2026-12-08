//
//  CreditsView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 07.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct CreditsView: View {
	let session: Session
	var track: Track?
	var album: Album?
	var embedded: Bool = false
	@State private var credits: [Credit]?
	
	@State private var loadingState: LoadingState = .loading
	@State private var width: CGFloat = 0
	
	/// From this width on, the credits are laid out like film credits: the role right-aligned in the left 40 %,
	/// the names left-aligned in the right 60 %
	private static let centeredMinimumWidth: CGFloat = 440
	private static let centerGap: CGFloat = 16
	private static let roleShare: CGFloat = 0.4
	
	private var isCentered: Bool {
		width >= Self.centeredMinimumWidth
	}
	
	private var roleWidth: CGFloat {
		((width - Self.centerGap) * Self.roleShare).rounded(.down)
	}
	
	private var namesWidth: CGFloat {
		width - Self.centerGap - roleWidth
	}
	
	var body: some View {
		Group {
			if embedded {
				// A scroll view centers content narrower than itself
				creditsContent
					.frame(maxWidth: .infinity, alignment: .leading)
			} else {
				ScrollView {
					VStack(alignment: .leading) {
						HStack {
							Text("Credits")
								.font(.title)
								.padding(.bottom)
							Spacer(minLength: 0)
						}
						creditsContent
					}
					.padding()
				}
			}
		}
		.task(id: album?.id ?? track?.id) {
			loadingState = .loading
			credits = nil
			var t: [Credit]?
			if let track {
				t = await track.getCredits(session: session)
			} else if let album {
				t = await album.credits(session: session)
			}
			
			if let t {
				credits = t
				loadingState = .successful
			} else {
				loadingState = .error
			}
		}
	}
	
	@ViewBuilder
	private var creditsContent: some View {
		VStack(alignment: .leading, spacing: 8) {
			if let credits = credits, !credits.isEmpty {
				ForEach(credits) { credit in
					Group {
						if isCentered {
							HStack(alignment: .top, spacing: Self.centerGap) {
								Text(credit.type)
									.bold()
									.multilineTextAlignment(.trailing)
									.frame(width: roleWidth, alignment: .trailing)
								contributors(of: credit)
									.frame(width: namesWidth, alignment: .leading)
							}
						} else {
							VStack(alignment: .leading, spacing: 2) {
								Text(credit.type)
									.bold()
								contributors(of: credit)
							}
						}
					}
					.padding(.bottom, embedded ? 4 : 8)
				}
				if !embedded {
					Spacer(minLength: 0)
				}
			} else if loadingState == .loading {
				if embedded {
					ProgressView()
						.controlSize(.small)
						.padding(.vertical, 4)
						.frame(width: isCentered ? roleWidth : nil, alignment: .trailing)
				} else {
					FullscreenLoadingSpinner(.loading)
				}
			} else {
				Text("No Credits available")
					.foregroundStyle(.secondary)
					.frame(width: isCentered ? roleWidth : nil, alignment: .trailing)
				if !embedded {
					Spacer(minLength: 0)
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.onGeometryChange(for: CGFloat.self) { proxy in
			proxy.size.width
		} action: { newWidth in
			width = newWidth
		}
	}
	
	private func contributors(of credit: Credit) -> some View {
		FlowLayout {
			ForEach(Array(credit.contributors.enumerated()), id: \.offset) { i, contributor in
				HStack(spacing: 0) {
					ContributorLink(contributor: contributor)
					if i < credit.contributors.count - 1 {
						Text(i == credit.contributors.count - 2 ? " & " : ", ")
					}
				}
			}
		}
	}
}

/// A contributor's name, linking to their artist view if they have an ID
private struct ContributorLink: View {
	let contributor: Contributor
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnIndex) private var columnIndex
	
	var body: some View {
		if let id = contributor.id {
			Button(contributor.name) {
				viewState.navigate(
					to: [.artist(id: id)],
					from: columnIndex
				)
				#if canImport(AppKit)
				viewState.window?.makeKeyAndOrderFront(nil)
				#endif
			}
			.buttonStyle(.hoverLink)
		} else {
			Text(contributor.name)
		}
	}
}
