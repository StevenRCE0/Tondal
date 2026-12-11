//
//  LoginWebContainer.swift
//  TidalSwift
//

import SwiftUI

struct LoginWebContainer: View {
	let url: URL
	var shouldInterceptRedirect: ((URL) -> Bool)? = nil
	var onRedirect: ((URL) -> Void)? = nil
	var isFinishing = false
	
	@State private var isLoading = false
	
	var body: some View {
		ZStack {
			LoginWebView(
				url: url,
				shouldInterceptRedirect: shouldInterceptRedirect,
				onRedirect: onRedirect,
				onLoadingChange: { isLoading = $0 }
			)
			if isLoading || isFinishing {
				ProgressView(isFinishing ? "Completing login…" : "Loading…")
					.padding(14)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Sheet.cornerRadius))
			}
		}
		.frame(maxWidth: .infinity)
		.frame(height: 430)
		.clipShape(RoundedRectangle(cornerRadius: Sheet.cornerRadius))
		.overlay(RoundedRectangle(cornerRadius: Sheet.cornerRadius).strokeBorder(.separator))
	}
}
