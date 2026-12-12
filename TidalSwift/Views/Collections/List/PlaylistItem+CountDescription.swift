extension Array where Element == MediaPlaylistEntry {
	var countDescription: String {
		let trackCount = count { $0.item.track != nil }
		let videoCount = count - trackCount
		var parts: [String] = []
		if trackCount > 0 || videoCount == 0 {
			parts.append(trackCount == 1 ? "1 Track" : "\(trackCount) Tracks")
		}
		if videoCount > 0 {
			parts.append(videoCount == 1 ? "1 Video" : "\(videoCount) Videos")
		}
		return parts.joined(separator: ", ")
	}
}

extension Array where Element == MediaPlaylistItem {
	var countDescription: String {
		map { MediaPlaylistEntry(id: .init($0.mediaID.description), item: $0) }.countDescription
	}
}
