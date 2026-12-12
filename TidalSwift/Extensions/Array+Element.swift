import Foundation

extension Array {
	func element(at index: Int) -> Element? {
		guard index < count else { return nil }
		return self[index]
	}
}
