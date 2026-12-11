//
//  LoginView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 16.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct LoginView: View {
	let loginInfo: LoginInfo
	let viewState: ViewState
	
	let session: Session
	
	@Environment(LibraryState.self) private var library
	
	@State private var chosenKind: LoginKind?
	
	private var kind: LoginKind? {
		loginInfo.addingKind ?? chosenKind
	}
	
	var body: some View {
		ScrollView {
			VStack(spacing: Sheet.sectionSpacing) {
				Image("Icon")
				Text("Tondal")
					.font(.largeTitle)
				
				if let kind {
					flow(for: kind)
				} else {
					choice
				}
			}
			.textFieldStyle(RoundedBorderTextFieldStyle())
			.padding()
		}
		.scrollBounceBehavior(.basedOnSize)
		.interactiveDismissDisabled()
		#if os(macOS)
		.frame(minWidth: 560, idealWidth: 620, minHeight: kind == nil ? 500 : 660)
		#endif
		.onDisappear {
			loginInfo.addingKind = nil
		}
	}

	private var choice: some View {
		VStack(spacing: Sheet.contentSpacing) {
			Text("Choose a Login")
				.font(.title2)
			
			HStack(alignment: .top, spacing: Sheet.contentSpacing) {
				ForEach(LoginKind.allCases, id: \.self) { kind in
					VStack(alignment: .leading, spacing: Sheet.itemSpacing) {
						LoginKindDescription(kind: kind)
						Spacer(minLength: 0)
						Button("Log in with \(kind.name)") {
							chosenKind = kind
						}
						.frame(maxWidth: .infinity)
					}
					.padding()
					.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
					.background(RoundedRectangle(cornerRadius: Sheet.cornerRadius).strokeBorder(.separator))
				}
			}
			.fixedSize(horizontal: false, vertical: true)
			
			Text("After logging in, you can add the other login under Account in the menu bar, to get both Hi-Res and Dolby Atmos.")
				.font(.callout)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
			
			DisclosureGroup("Log in with a Refresh Token") {
				RefreshTokenLogin(session: session, onSuccess: successfulLogin)
			}
		}
	}

	private func flow(for kind: LoginKind) -> some View {
		VStack(spacing: Sheet.contentSpacing) {
			Text(loginInfo.addingKind == nil ? "\(kind.name) Login" : "Add \(kind.name) Login")
				.font(.title2)
			
			LoginKindDescription(kind: kind, isAdding: loginInfo.addingKind != nil)
				.frame(maxWidth: .infinity, alignment: .leading)
			
			switch kind {
			case .device:
				DeviceLogin(session: session, onSuccess: successfulLogin)
			case .pkce:
				PKCELogin(session: session, onSuccess: successfulLogin)
			}
			
			Button(loginInfo.addingKind == nil ? "Back" : "Cancel") {
				if loginInfo.addingKind == nil {
					chosenKind = nil
				} else {
					loginInfo.showModal = false
				}
			}
			.keyboardShortcut(loginInfo.addingKind == nil ? nil : .cancelAction)
		}
	}
	
	private func successfulLogin() {
		loginInfo.loginKinds = session.loginKinds
		session.saveConfig()
		library.refresh()
		let isFirstLogin = loginInfo.addingKind == nil
		loginInfo.addingKind = nil
		loginInfo.showModal = false
		if isFirstLogin {
			viewState.push(view: TidalSwiftView(viewType: .libraryTracks))
		}
	}
}
