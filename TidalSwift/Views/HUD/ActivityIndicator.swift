import SwiftUI
import TidalSwiftLib

struct ActivityIndicator: View {
	var isDownloadsExpanded = false
	var toggleDownloads: () -> Void = {}
	
	@Environment(DownloadStatus.self) private var downloadStatus: DownloadStatus?
	@Environment(Offline.self) private var offline: Offline?
	@Environment(ViewState.self) private var viewState
	
	@State private var showsLoading = false
	
	var body: some View {
		ZStack {
			if offline?.isSyncing == true || downloadStatus?.tasks.isEmpty == false {
				DownloadIndicator(isExpanded: isDownloadsExpanded, action: toggleDownloads)
			} else if showsLoading {
				ProgressView()
					.controlSize(.small)
					.scaleEffect(0.75)
					.frame(width: 16, height: 16)
					.help("Loading")
					.accessibilityLabel("Loading")
					.transition(.opacity)
			}
		}
		.task(id: viewState.isLoading) {
			if viewState.isLoading {
				try? await Task.sleep(for: .milliseconds(150))
				guard !Task.isCancelled else { return }
			}
			withAnimation(PlayerBar.loadingAnimation) {
				showsLoading = viewState.isLoading
			}
		}
	}
}
