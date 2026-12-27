import Foundation

nonisolated extension Array where Element: Sendable {
	/// Maps the elements without holding up the caller's actor, for lists long enough to notice
	@concurrent
	func mappedInBackground<Result: Sendable>(_ transform: @Sendable (Element) -> Result) async -> [Result] {
		map(transform)
	}
}
