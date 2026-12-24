import SwiftUI

struct SonosButtonLearningView: View {
	let group: SonosGroupTarget

	@Environment(SonosManager.self) private var sonosManager
	@Environment(\.dismiss) private var dismiss

	private var learner: SonosButtonLearner { sonosManager.buttonLearner }

	var body: some View {
		SonosButtonLearningStatus(groupName: group.displayName, state: learner.state)
			.frame(width: 360, height: 260)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					if learner.state != .learned {
						Button("Cancel") {
							dismiss()
						}
					}
				}
				ToolbarItem(placement: .confirmationAction) {
					switch learner.state {
					case .learned:
						Button("Done") {
							dismiss()
						}
					case .timedOut, .unsupported:
						Button("Try Again") {
							learner.start(with: group)
						}
					case .waitingForFirstPress, .waitingForSecondPress:
						EmptyView()
					}
				}
			}
			.onAppear {
				learner.start(with: group)
			}
			.onDisappear {
				learner.cancel()
			}
	}
}

struct SonosButtonLearningStatus: View {
	let groupName: String
	let state: SonosButtonLearner.State

	private var title: String {
		switch state {
		case .waitingForFirstPress: "Press the Play Button"
		case .waitingForSecondPress: "Press It Again"
		case .learned: "Play Button Learned"
		case .unsupported: "Not Supported"
		case .timedOut: "No Press Recognized"
		}
	}

	private var systemImage: String {
		switch state {
		case .waitingForFirstPress, .waitingForSecondPress: "hand.tap"
		case .learned: "checkmark.circle"
		case .unsupported, .timedOut: "exclamationmark.triangle"
		}
	}

	private var description: String {
		switch state {
		case .waitingForFirstPress: "Press the play button on \(groupName)."
		case .waitingForSecondPress: "Once more, to confirm."
		case .learned: "Tondal now recognizes the play button of \(groupName)."
		case .unsupported: "\(groupName) doesn’t report its button presses."
		case .timedOut: "Tondal didn’t notice the button on \(groupName)."
		}
	}

	var body: some View {
		ContentUnavailableView {
			Label(title, systemImage: systemImage)
		} description: {
			Text(description)
		} actions: {
			if state == .waitingForFirstPress || state == .waitingForSecondPress {
				ProgressView()
					.controlSize(.small)
			}
		}
	}
}

#Preview {
	SonosButtonLearningStatus(groupName: "Living Room", state: .waitingForFirstPress)
}
