import Foundation

/// A random order that lasts as long as the instance.
/// An item's place depends only on its ID, so filtering or adding items doesn't reshuffle the others.
struct RandomOrder {
	private let seed = UUID()
	
	func sorted<Item: Identifiable>(_ items: [Item]) -> [Item] {
		items
			.map { (item: $0, rank: rank(of: $0.id)) }
			.sorted { $0.rank < $1.rank }
			.map(\.item)
	}
	
	private func rank(of id: some Hashable) -> Int {
		var hasher = Hasher()
		hasher.combine(seed)
		hasher.combine(id)
		return hasher.finalize()
	}
}
