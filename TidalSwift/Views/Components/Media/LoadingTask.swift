//
//  LoadingTask.swift
//  TidalSwift
//

import SwiftUI

extension View {
	func loadingTask<ID: Equatable>(id: ID, _ action: @escaping () async -> Void) -> some View {
		modifier(LoadingTask(id: id, action: action))
	}
	
	func loadingTask(_ action: @escaping () async -> Void) -> some View {
		modifier(LoadingTask(id: 0, action: action))
	}
}

private struct LoadingTask<ID: Equatable>: ViewModifier {
	let id: ID
	let action: () async -> Void
	
	@Environment(ViewState.self) private var viewState
	
	func body(content: Content) -> some View {
		content
			.task(id: id) {
				await viewState.loading(action)
			}
	}
}
