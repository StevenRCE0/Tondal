import Foundation

extension [MediaArtist] {
	/// "A", "A & B", "A, B & C"
	func formArtistString() -> String {
		guard let last, count > 1 else {
			return first?.name ?? ""
		}
		return dropLast().map(\.name).joined(separator: ", ") + " & " + last.name
	}
}
