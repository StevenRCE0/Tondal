//
//  SubscriptionInfoView.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct SubscriptionInfoView: View {
	let subscription: Subscription
	
	var body: some View {
		VStack(alignment: .leading) {
			Text("")
			Group {
				Text("Valid until")
					.bold()
				Text(DateFormatter.dateOnly.string(from: subscription.validUntil))
				Text("")
				Text("Status")
					.bold()
				Text(subscription.status)
				Text("")
				
			}
			Group {
				Text("Subscription Type")
					.bold()
				Text(subscription.subscription.type)
				Text("")
				Text("Offline Grace Period")
					.bold()
				Text("\(subscription.subscription.offlineGracePeriod)")
				Text("")
			}
			Group {
				Text("Highest possible Audio Quality")
					.bold()
				Text(subscription.highestSoundQuality)
				Text("")
				Text("Premium Access")
					.bold()
				Text(subscription.premiumAccess ? "Yes" : "No")
				Text("")
				Text("Can get Trial")
					.bold()
				Text(subscription.canGetTrial ? "Yes" : "No")
				Text("")
			}
			Group {
				Text("Payment Type")
					.bold()
				Text(subscription.paymentType)
			}
		}
	}
}
