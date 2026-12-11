//
//  UserInfoView.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct UserInfoView: View {
	let user: User
	let session: Session
	
	var body: some View {
		VStack(alignment: .leading) {
			Text("")
			Group {
				Text("ID")
					.bold()
				Text(String(user.id))
				Text("")
				Text("Username")
					.bold()
				Text(user.username)
				Text("")
				Text("First Name")
					.bold()
				Text(user.firstName ?? "–")
				Text("")
				
			}
			Group {
				Text("Last Name")
					.bold()
				Text(user.lastName ?? "–")
				Text("")
				Text("E-Mail")
					.bold()
				Text(user.email)
				Text("")
				Text("Country Code")
					.bold()
				Text(user.countryCode)
				Text("")
			}
			Group {
				Text("Account Created")
					.bold()
				Text(DateFormatter.dateOnly.string(from: user.created))
				Text("")
				Text("Newsletter active")
					.bold()
				Text(user.newsletter ? "Yes" : "No")
				Text("")
				Text("EULA accepted")
					.bold()
				Text(user.acceptedEULA ? "Yes" : "No")
				Text("")
				
			}
			Group {
				Text("Gender")
					.bold()
				Text(user.gender ?? "–")
				Text("")
				Text("Date of Birth")
					.bold()
				Text(user.dateOfBirth.map { DateFormatter.dateOnly.string(from: $0) } ?? "–")
				
				if let faceBookUid = user.facebookUid {
					Text("")
					Text("Facebook User ID")
						.bold()
					Text(String(faceBookUid))
				}
			}
		}
	}
}
