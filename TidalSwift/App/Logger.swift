import Foundation
import OSLog

extension Logger {
	nonisolated init(category: String) {
		self.init(subsystem: Bundle.main.bundleIdentifier ?? "org.rcex.TidalSwift", category: category)
	}
}
