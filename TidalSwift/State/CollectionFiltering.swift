import Foundation

enum ReleaseEra: String, CaseIterable, Identifiable, Hashable {
	case all
	case decade2020s
	case decade2010s
	case decade2000s
	case decade1990s
	case decade1980s
	case before1980
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .all: return "All"
		case .decade2020s: return "2020s"
		case .decade2010s: return "2010s"
		case .decade2000s: return "2000s"
		case .decade1990s: return "1990s"
		case .decade1980s: return "1980s"
		case .before1980: return "Before 1980"
		}
	}
	
	var summaryPhrase: String? {
		switch self {
		case .all: return nil
		case .decade2020s: return "released in 2020s"
		case .decade2010s: return "released in 2010s"
		case .decade2000s: return "released in 2000s"
		case .decade1990s: return "released in 1990s"
		case .decade1980s: return "released in 1980s"
		case .before1980: return "released before 1980"
		}
	}
	
	func matches(_ date: Date?) -> Bool {
		guard self != .all else { return true }
		guard let date else { return false }
		let year = Calendar.current.component(.year, from: date)
		switch self {
		case .all: return true
		case .decade2020s: return (2020...2029).contains(year)
		case .decade2010s: return (2010...2019).contains(year)
		case .decade2000s: return (2000...2009).contains(year)
		case .decade1990s: return (1990...1999).contains(year)
		case .decade1980s: return (1980...1989).contains(year)
		case .before1980: return year < 1980
		}
	}
}

enum ExplicitFilter: String, CaseIterable, Identifiable, Hashable {
	case all
	case clean
	case explicit
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .all: return "All"
		case .clean: return "Clean"
		case .explicit: return "Explicit"
		}
	}
	
	var summaryPhrase: String? {
		switch self {
		case .all: return nil
		case .clean: return "clean only"
		case .explicit: return "explicit only"
		}
	}
	
	func matches(_ isExplicit: Bool?) -> Bool {
		switch self {
		case .all: return true
		case .clean: return !(isExplicit ?? false)
		case .explicit: return isExplicit ?? false
		}
	}
}

enum AudioFormat: String, CaseIterable, Identifiable, Hashable {
	case hiRes
	case dolbyAtmos
	case sony360RA
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .hiRes: "Hi-Res"
		case .dolbyAtmos: "Dolby Atmos"
		case .sony360RA: "360 RA"
		}
	}
	
	var fullTitle: String {
		switch self {
		case .hiRes: "Hi-Res Lossless"
		case .dolbyAtmos: "Dolby Atmos"
		case .sony360RA: "360 Reality Audio"
		}
	}
	
	var systemImage: String {
		switch self {
		case .hiRes: "r.circle"
		case .dolbyAtmos: "d.circle"
		case .sony360RA: "0.circle"
		}
	}
	
	static func of(bestQuality: AudioQualityTier?, hasSpatialAudio: Bool) -> [AudioFormat] {
		allCases.filter {
			switch $0 {
			case .hiRes: bestQuality == .hiResLossless
			case .dolbyAtmos: hasSpatialAudio
			case .sony360RA: false
			}
		}
	}
}

extension MediaTrack {
	var audioFormats: [AudioFormat] { AudioFormat.of(bestQuality: bestQuality, hasSpatialAudio: hasSpatialAudio) }
}

extension MediaAlbum {
	var audioFormats: [AudioFormat] { AudioFormat.of(bestQuality: bestQuality, hasSpatialAudio: hasSpatialAudio) }
	
	/// Its best format, as the album's info shows it
	var formatTitle: String? {
		if let format = audioFormats.first {
			return format.fullTitle
		}
		return switch bestQuality {
		case .hiResLossless: "Hi-Res Lossless"
		case .lossless: "Lossless"
		case .lossyHigh: "High"
		case .lossyLow: "Low"
		case nil: nil
		}
	}
}

enum AlbumReleaseTypeFilter: String, CaseIterable, Identifiable, Hashable {
	case all
	case albums
	case epsAndSingles
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .all: return "All"
		case .albums: return "Albums"
		case .epsAndSingles: return "EPs & Singles"
		}
	}
	
	var summaryPhrase: String? {
		switch self {
		case .all: return nil
		case .albums: return "albums only"
		case .epsAndSingles: return "EPs & singles"
		}
	}
	
	func matches(_ kind: MediaAlbumKind) -> Bool {
		switch self {
		case .all:
			return true
		case .albums:
			return kind == .album
		case .epsAndSingles:
			return kind == .ep || kind == .single
		}
	}
}

enum TrackDurationFilter: String, CaseIterable, Identifiable, Hashable {
	case all
	case short
	case medium
	case long
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .all: return "Any"
		case .short: return "< 3 min"
		case .medium: return "3–6 min"
		case .long: return "> 6 min"
		}
	}
	
	var summaryPhrase: String? {
		switch self {
		case .all: return nil
		case .short: return "under 3 min"
		case .medium: return "3–6 min"
		case .long: return "over 6 min"
		}
	}
	
	func matches(duration: Int) -> Bool {
		switch self {
		case .all: return true
		case .short: return duration < 180
		case .medium: return (180...360).contains(duration)
		case .long: return duration > 360
		}
	}
}

enum PlaylistTypeFilter: String, CaseIterable, Identifiable, Hashable {
	case all
	case user
	case editorial
	case artist
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .all: return "All"
		case .user: return "User"
		case .editorial: return "Editorial"
		case .artist: return "Artist"
		}
	}
	
	var summaryPhrase: String? {
		switch self {
		case .all: return nil
		case .user: return "user playlists"
		case .editorial: return "editorial playlists"
		case .artist: return "artist playlists"
		}
	}
	
	func matches(_ type: MediaPlaylistKind) -> Bool {
		switch self {
		case .all: return true
		case .user: return type == .user
		case .editorial: return type == .editorial
		case .artist: return type == .artist
		}
	}
}

enum PlaylistVisibilityFilter: String, CaseIterable, Identifiable, Hashable {
	case all
	case publicOnly
	case privateOnly
	
	var id: Self { self }
	
	var title: String {
		switch self {
		case .all: return "All"
		case .publicOnly: return "Public"
		case .privateOnly: return "Private"
		}
	}
	
	var summaryPhrase: String? {
		switch self {
		case .all: return nil
		case .publicOnly: return "public"
		case .privateOnly: return "private"
		}
	}
	
	func matches(isPublic: Bool) -> Bool {
		switch self {
		case .all: return true
		case .publicOnly: return isPublic
		case .privateOnly: return !isPublic
		}
	}
}

struct AlbumFilter: Equatable {
	var searchText = ""
	var releaseEra: ReleaseEra = .all
	var audioFormats: Set<AudioFormat> = []
	var releaseType: AlbumReleaseTypeFilter = .all
	var explicit: ExplicitFilter = .all
	var offlineOnly = false
	
	var trimmedSearchText: String {
		searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	var hasActiveFilters: Bool {
		!trimmedSearchText.isEmpty || hasActiveOptions
	}
	
	/// Whether a filter option is set, apart from the search, which comes from the sidebar's search field
	var hasActiveOptions: Bool {
		releaseEra != .all ||
			!audioFormats.isEmpty ||
			releaseType != .all ||
			explicit != .all ||
			offlineOnly
	}
	
	mutating func reset() {
		searchText = ""
		resetOptions()
	}
	
	/// Resets the filter options, keeping the search
	mutating func resetOptions() {
		releaseEra = .all
		audioFormats = []
		releaseType = .all
		explicit = .all
		offlineOnly = false
	}
	
	func matches(_ album: MediaAlbum, isOffline: (MediaAlbum) -> Bool) -> Bool {
		let query = trimmedSearchText
		if !query.isEmpty {
			let matchesTitle = album.title.localizedCaseInsensitiveContains(query)
			let matchesArtist = album.artists.formArtistString().localizedCaseInsensitiveContains(query)
			guard matchesTitle || matchesArtist else { return false }
		}
		guard releaseEra.matches(album.releaseDate) else { return false }
		if !audioFormats.isEmpty {
			guard !audioFormats.isDisjoint(with: album.audioFormats) else { return false }
		}
		guard releaseType.matches(album.kind) else { return false }
		guard explicit.matches(album.isExplicit) else { return false }
		if offlineOnly && !isOffline(album) { return false }
		return true
	}
	
	var summaryParts: [String] {
		var parts: [String] = []
		if let era = releaseEra.summaryPhrase { parts.append(era) }
		if !audioFormats.isEmpty {
			let names = AudioFormat.allCases.filter { audioFormats.contains($0) }.map(\.title)
			parts.append(names.joined(separator: " / "))
		}
		if let type = releaseType.summaryPhrase { parts.append(type) }
		if let exp = explicit.summaryPhrase { parts.append(exp) }
		if offlineOnly { parts.append("downloaded only") }
		return parts
	}
}

struct TrackFilter: Equatable {
	var searchText = ""
	var releaseEra: ReleaseEra = .all
	var audioFormats: Set<AudioFormat> = []
	var duration: TrackDurationFilter = .all
	var explicit: ExplicitFilter = .all
	var offlineOnly = false
	
	var trimmedSearchText: String {
		searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	var hasActiveFilters: Bool {
		!trimmedSearchText.isEmpty || hasActiveOptions
	}
	
	/// Whether a filter option is set, apart from the search, which comes from the sidebar's search field
	var hasActiveOptions: Bool {
		releaseEra != .all ||
			!audioFormats.isEmpty ||
			duration != .all ||
			explicit != .all ||
			offlineOnly
	}
	
	mutating func reset() {
		searchText = ""
		resetOptions()
	}
	
	/// Resets the filter options, keeping the search
	mutating func resetOptions() {
		releaseEra = .all
		audioFormats = []
		duration = .all
		explicit = .all
		offlineOnly = false
	}
	
	func matches(_ track: MediaTrack, isOffline: (MediaTrack) -> Bool) -> Bool {
		let query = trimmedSearchText
		if !query.isEmpty {
			let matchesTitle = track.title.localizedCaseInsensitiveContains(query)
			let matchesArtist = track.artists.formArtistString().localizedCaseInsensitiveContains(query)
			let matchesAlbum = track.album?.title.localizedCaseInsensitiveContains(query) ?? false
			guard matchesTitle || matchesArtist || matchesAlbum else { return false }
		}
		guard releaseEra.matches(track.album?.releaseDate) else { return false }
		if !audioFormats.isEmpty {
			guard !audioFormats.isDisjoint(with: track.audioFormats) else { return false }
		}
		guard duration.matches(duration: Int(track.duration)) else { return false }
		guard explicit.matches(track.isExplicit) else { return false }
		if offlineOnly && !isOffline(track) { return false }
		return true
	}
	
	var summaryParts: [String] {
		var parts: [String] = []
		if let era = releaseEra.summaryPhrase { parts.append(era) }
		if !audioFormats.isEmpty {
			let names = AudioFormat.allCases.filter { audioFormats.contains($0) }.map(\.title)
			parts.append(names.joined(separator: " / "))
		}
		if let dur = duration.summaryPhrase { parts.append(dur) }
		if let exp = explicit.summaryPhrase { parts.append(exp) }
		if offlineOnly { parts.append("downloaded only") }
		return parts
	}
}

struct PlaylistFilter: Equatable {
	var searchText = ""
	var type: PlaylistTypeFilter = .all
	var visibility: PlaylistVisibilityFilter = .all
	var offlineOnly = false
	
	var trimmedSearchText: String {
		searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	var hasActiveFilters: Bool {
		!trimmedSearchText.isEmpty || hasActiveOptions
	}
	
	/// Whether a filter option is set, apart from the search, which comes from the sidebar's search field
	var hasActiveOptions: Bool {
		type != .all ||
			visibility != .all ||
			offlineOnly
	}
	
	mutating func reset() {
		searchText = ""
		resetOptions()
	}
	
	/// Resets the filter options, keeping the search
	mutating func resetOptions() {
		type = .all
		visibility = .all
		offlineOnly = false
	}
	
	func matches(_ playlist: MediaPlaylist, isOffline: (MediaPlaylist) -> Bool) -> Bool {
		let query = trimmedSearchText
		if !query.isEmpty {
			guard playlist.title.localizedCaseInsensitiveContains(query) else { return false }
		}
		guard type.matches(playlist.kind) else { return false }
		guard visibility.matches(isPublic: playlist.isPublic) else { return false }
		if offlineOnly && !isOffline(playlist) { return false }
		return true
	}
	
	var summaryParts: [String] {
		var parts: [String] = []
		if let typePhrase = type.summaryPhrase { parts.append(typePhrase) }
		if let visPhrase = visibility.summaryPhrase { parts.append(visPhrase) }
		if offlineOnly { parts.append("downloaded only") }
		return parts
	}
}

struct VideoFilter: Equatable {
	var searchText = ""
	var releaseEra: ReleaseEra = .all
	var explicit: ExplicitFilter = .all
	var offlineOnly = false
	
	var trimmedSearchText: String {
		searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	var hasActiveFilters: Bool {
		!trimmedSearchText.isEmpty || hasActiveOptions
	}
	
	/// Whether a filter option is set, apart from the search, which comes from the sidebar's search field
	var hasActiveOptions: Bool {
		releaseEra != .all ||
			explicit != .all ||
			offlineOnly
	}
	
	mutating func reset() {
		searchText = ""
		resetOptions()
	}
	
	/// Resets the filter options, keeping the search
	mutating func resetOptions() {
		releaseEra = .all
		explicit = .all
		offlineOnly = false
	}
	
	func matches(_ video: MediaVideo, isOffline: (MediaVideo) -> Bool) -> Bool {
		let query = trimmedSearchText
		if !query.isEmpty {
			let matchesTitle = video.title.localizedCaseInsensitiveContains(query)
			let matchesArtist = video.artists.formArtistString().localizedCaseInsensitiveContains(query)
			guard matchesTitle || matchesArtist else { return false }
		}
		guard releaseEra.matches(video.releaseDate) else { return false }
		guard explicit.matches(video.isExplicit) else { return false }
		if offlineOnly && !isOffline(video) { return false }
		return true
	}
	
	var summaryParts: [String] {
		var parts: [String] = []
		if let era = releaseEra.summaryPhrase { parts.append(era) }
		if let exp = explicit.summaryPhrase { parts.append(exp) }
		if offlineOnly { parts.append("downloaded only") }
		return parts
	}
}

enum CollectionSummaryBuilder {
	/// The header title of a collection. A search in it replaces the name,
	/// worded the same for the service catalogue and the library.
	static func title(_ collectionTitle: String, searchingFor query: String) -> String {
		query.isEmpty ? collectionTitle : "Searching for “\(query)”"
	}
	
	/// Where a search looks, such as the service catalogue or a library collection
	static func searchScope(_ scope: String) -> String {
		"in \(scope)"
	}
	
	/// - Parameter searchScope: Where the collection's search looks, while it has one
	static func description(
		sortTitle: String?,
		sortReversed: Bool,
		filterParts: [String],
		searchScope scope: String? = nil
	) -> String {
		var parts: [String] = []
		if let scope {
			parts.append(searchScope(scope))
		}
		if let sortTitle {
			let direction = sortReversed ? " ↓" : ""
			parts.append("sorted by \(sortTitle.lowercased())\(direction)")
		}
		parts.append(contentsOf: filterParts)
		return parts.joined(separator: ", ")
	}
	
	static func countSubtitle(
		filteredCount: Int,
		totalCount: Int,
		singular: String,
		plural: String
	) -> String {
		let unit = totalCount == 1 && filteredCount == 1 ? singular : plural
		if filteredCount == totalCount {
			return "\(totalCount) \(unit)"
		} else {
			return "\(filteredCount) of \(totalCount) \(plural)"
		}
	}
}
