//
//  AccountInfoView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 04.11.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct AccountInfoView: View {
	let session: Session
	@State private var user: User?
	@State private var subscription: Subscription?
	
	@State private var loadingState: LoadingState = .loading
	
	var body: some View {
		ScrollView {
			VStack(alignment: .leading) {
				if loadingState == .successful, let user = user, let subscription = subscription {
					HStack {
						VStack {
							Text("User")
								.font(.title)
							if let pictureUrl = user.pictureUrl(session: session, resolution: 210) {
								AsyncImage(url: pictureUrl, maxPixelSize: 210)
								.frame(width: 100, height: 100)
								.cornerRadius(Artwork.cornerRadius)
								.accessibilityHidden(true)
							}
							UserInfoView(user: user, session: session)
							Spacer(minLength: 0)
						}
						.padding()
						Divider()
						VStack {
							Text("Subscription")
								.font(.title)
							SubscriptionInfoView(subscription: subscription)
							Spacer(minLength: 0)
						}
						.padding()
						Spacer(minLength: 0)
					}
				} else if loadingState == .loading {
					FullscreenLoadingSpinner(.loading)
				} else {
					Text("Cannot access user or subscription info")
						.foregroundStyle(.secondary)
					Spacer(minLength: 0)
				}
			}
		}
		.loadingTask {
			var tUser: User?
			let tSubscription: Subscription?
			
			if let userId = await session.userId {
				tUser = await session.user(userId: userId)
			}
			tSubscription = await session.subscriptionInfo()
			
			if tUser != nil && tSubscription != nil {
				user = tUser
				subscription = tSubscription
				loadingState = .successful
			} else {
				loadingState = .error
			}
		}
	}
}
