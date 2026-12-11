//
//  DeviceLogin.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct DeviceLogin: View {
	let session: Session
	let onSuccess: () -> Void
	
	@Environment(\.openURL) private var openURL
	
	@State private var authorizationTask: Task<Void, Never>?
	@State private var authState: Session.AuthorizationState = .waiting
	@State private var counter = 300
	
	var body: some View {
		VStack(spacing: Sheet.contentSpacing) {
			switch authState {
			case .waiting:
				ProgressView("Starting login…")
					.frame(maxWidth: .infinity, minHeight: 420)
			case .pending(loginUrl: let loginUrl, expiration: _):
				LoginWebContainer(url: loginUrl)
				
				HStack {
					if counter > 0 {
						Text("Time remaining: \(counter)s")
							.foregroundStyle(.secondary)
							.monospacedDigit()
							.task {
								while counter > 0 {
									do {
										try await Task.sleep(for: .seconds(1))
									} catch {
										return
									}
									counter -= 1
								}
							}
					} else {
						Text("Time expired")
							.foregroundStyle(.red)
					}
					
					Spacer()
					
					Button("Restart", action: start)
					
					Button("Open in Browser") {
						openURL(loginUrl)
					}
				}
				.font(.callout)
			case .success:
				ProgressView("Completing login…")
					.frame(maxWidth: .infinity, minHeight: 420)
			case .failure(let error):
				VStack(spacing: Sheet.contentSpacing) {
					Text(loginMessage(for: error))
						.foregroundStyle(.red)
					Button("Try Again", action: start)
				}
				.frame(maxWidth: .infinity, minHeight: 160)
			}
		}
		.onAppear {
			if case .waiting = authState {
				start()
			}
		}
		.onDisappear {
			authorizationTask?.cancel()
		}
	}
	
	private func start() {
		authorizationTask?.cancel()
		authState = .waiting
		authorizationTask = Task {
			for await state in session.startAuthorization() {
				authState = state
				switch state {
				case .waiting, .failure:
					break
				case .pending:
					counter = 300
				case .success:
					onSuccess()
				}
			}
		}
	}
}
