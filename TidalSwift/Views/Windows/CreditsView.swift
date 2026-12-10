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
	
	/// Only sets how a wrapped role aligns: CreditRowLayout picks the arrangement from the width it gets itself
	private var isCentered: Bool {
		width >= CreditRowLayout.centeredMinimumWidth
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
					CreditRowLayout {
						Text(credit.type)
							.bold()
							.multilineTextAlignment(isCentered ? .trailing : .leading)
						contributors(of: credit)
					}
					.padding(.bottom, embedded ? 4 : 8)
				}
				if !embedded {
					Spacer(minLength: 0)
				}
			} else if loadingState == .loading {
				if embedded {
					CreditRowLayout {
						ProgressView()
							.controlSize(.small)
							.padding(.vertical, 4)
					}
				} else {
					FullscreenLoadingSpinner(.loading)
				}
			} else {
				CreditRowLayout {
					Text("No Credits available")
						.foregroundStyle(.secondary)
						.multilineTextAlignment(isCentered ? .trailing : .leading)
				}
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
	
	/// One contributor per line. Tidal lists the contributors it has no artist for as one name joined with commas or ampersands,
	/// so those are split up too. Linked names stay whole, as they are a single artist (like "Earth, Wind & Fire").
	private func contributors(of credit: Credit) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			ForEach(Array(lines(of: credit).enumerated()), id: \.offset) { _, line in
				if let contributor = line.contributor {
					ContributorLink(contributor: contributor)
				} else {
					Text(line.name)
				}
			}
		}
		.multilineTextAlignment(.leading)
	}
	
	private func lines(of credit: Credit) -> [(name: String, contributor: Contributor?)] {
		credit.contributors.flatMap { contributor -> [(name: String, contributor: Contributor?)] in
			if contributor.id != nil {
				return [(contributor.name, contributor)]
			}
			return contributor.name
				.replacingOccurrences(of: "&", with: ",")
				.split(separator: ",")
				.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
				.filter { !$0.isEmpty }
				.map { ($0, nil) }
		}
	}
}

/// Lays out a credit like film credits once there's room: the role right-aligned in the left 40 %,
/// the names left-aligned in the right 60 %. Narrower, the names go below the role.
/// Both shares come from the width the layout is offered, so they shrink with the column.
private struct CreditRowLayout: Layout {
	static let centeredMinimumWidth: CGFloat = 440
	private static let centerGap: CGFloat = 16
	private static let roleShare: CGFloat = 0.4
	private static let stackedSpacing: CGFloat = 2
	
	private struct Columns {
		var centered: Bool
		var roleWidth: CGFloat
		var namesWidth: CGFloat
	}
	
	private func columns(for width: CGFloat) -> Columns {
		guard width >= Self.centeredMinimumWidth else {
			return Columns(centered: false, roleWidth: width, namesWidth: width)
		}
		let roleWidth = ((width - Self.centerGap) * Self.roleShare).rounded(.down)
		return Columns(centered: true, roleWidth: roleWidth, namesWidth: width - Self.centerGap - roleWidth)
	}
	
	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
		let columns = columns(for: width)
		let role = subviews.first?.sizeThatFits(ProposedViewSize(width: columns.roleWidth, height: nil)) ?? .zero
		let names = subviews.dropFirst().first?.sizeThatFits(ProposedViewSize(width: columns.namesWidth, height: nil))
		guard let names else {
			return CGSize(width: width, height: role.height)
		}
		if columns.centered {
			return CGSize(width: width, height: max(role.height, names.height))
		}
		return CGSize(width: width, height: role.height + Self.stackedSpacing + names.height)
	}
	
	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		let columns = columns(for: bounds.width)
		guard let role = subviews.first else {
			return
		}
		let roleProposal = ProposedViewSize(width: columns.roleWidth, height: nil)
		let namesProposal = ProposedViewSize(width: columns.namesWidth, height: nil)
		if columns.centered {
			role.place(at: CGPoint(x: bounds.minX + columns.roleWidth, y: bounds.minY), anchor: .topTrailing, proposal: roleProposal)
			subviews.dropFirst().first?.place(
				at: CGPoint(x: bounds.maxX - columns.namesWidth, y: bounds.minY),
				anchor: .topLeading,
				proposal: namesProposal
			)
		} else {
			role.place(at: bounds.origin, anchor: .topLeading, proposal: roleProposal)
			let roleHeight = role.sizeThatFits(roleProposal).height
			subviews.dropFirst().first?.place(
				at: CGPoint(x: bounds.minX, y: bounds.minY + roleHeight + Self.stackedSpacing),
				anchor: .topLeading,
				proposal: namesProposal
			)
		}
	}
}

/// A contributor's name, linking to their artist view if they have an ID
private struct ContributorLink: View {
	let contributor: Contributor
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	
	var body: some View {
		if let id = contributor.id {
			Button(contributor.name) {
				viewState.navigate(
					to: [.artist(id: id)],
					from: columnID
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
