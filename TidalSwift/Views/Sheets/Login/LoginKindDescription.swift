//
//  LoginKindDescription.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct LoginKindDescription: View {
	let kind: LoginKind
	var isAdding = false
	
	var body: some View {
		VStack(alignment: .leading, spacing: Sheet.fieldSpacing) {
			if !isAdding {
				Text(kind.name)
					.font(.headline)
			}
			ForEach(kind.advantages, id: \.self) { advantage in
				Label(advantage, systemImage: "checkmark.circle")
			}
			if !isAdding {
				ForEach(kind.limitations, id: \.self) { limitation in
					Label(limitation, systemImage: "xmark.circle")
						.foregroundStyle(.secondary)
				}
			}
			if isAdding {
				Text("Your \(kind.other.name) login stays. Tondal uses each login for what it does best.")
					.font(.callout)
					.foregroundStyle(.secondary)
			}
			Text(kind.loginSteps)
				.font(.callout)
				.foregroundStyle(.secondary)
		}
		.fixedSize(horizontal: false, vertical: true)
	}
}
