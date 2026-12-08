//
//  Track+ClassicalWork.swift
//  TidalSwift
//
//  Tidal has no work or movement fields, so classical tracks carry both in the title,
//  e.g. "Symphony No. 5 in C Minor, Op. 67: I. Allegro con brio".
//

import Foundation
import TidalSwiftLib

/// A track title split into the composer, the work and the movement (or number, scene, variation) within it
struct ClassicalTitle: Equatable {
	/// Only set when the title starts with it, as in "Beethoven: Piano Sonata No. 1 in F Minor, Op. 2 No. 1: I. Allegro"
	let composer: String?
	let work: String
	let movement: String
	
	private typealias Parts = (work: Substring, movement: Substring)
	
	init?(parsing title: String) {
		switch (Self.splitComposer(title), Self.split(title[...])) {
		case let ((composer, parts)?, _):
			(self.composer, work, movement) = (String(composer), String(parts.work), String(parts.movement))
		case let (nil, parts?):
			(composer, work, movement) = (nil, String(parts.work), String(parts.movement))
		case (nil, nil):
			return nil
		}
	}
	
	/// A composer in front of a title that is classical without it
	private static func splitComposer(_ title: String) -> (composer: Substring, parts: Parts)? {
		guard let match = title.wholeMatch(of: Patterns.composerPrefixed),
			  match.composer.split(separator: " ").count <= 4,
			  !match.composer.contains(Patterns.workForm),
			  let parts = split(match.rest),
			  // "Die Zauberflöte: Act I: No. 1 Introduktion" names the work first, not the composer
			  parts.work.prefixMatch(of: Patterns.partOfWork) == nil
		else { return nil }
		return (match.composer, parts)
	}
	
	private static func split(_ title: Substring) -> Parts? {
		switch (title.wholeMatch(of: Patterns.colonSeparated), title.wholeMatch(of: Patterns.dashSeparated)) {
		// "Goldberg Variations, BWV 988: Aria", "Requiem in D Minor, K. 626: III. Sequentia: Dies irae"
		case let (match?, _) where isWork(match.work) || isMovement(match.movement):
			(match.work, match.movement)
		// Older releases: "Cello Suite No. 1 in G Major - I. Prélude". A dash alone is too common, so the movement has to be numbered.
		case let (_, match?) where isMovement(match.movement):
			(match.work, match.movement)
		default:
			nil
		}
	}
	
	private static func isWork(_ work: Substring) -> Bool {
		work.contains(Patterns.catalogueNumber) || work.contains(Patterns.workForm)
	}
	
	private static func isMovement(_ movement: Substring) -> Bool {
		movement.prefixMatch(of: Patterns.numberedMovement) != nil || movement.prefixMatch(of: Patterns.namedMovement) != nil
	}
}

private enum Patterns {
	/// A name of up to a few words before the first colon: "Beethoven", "J.S. Bach", "Carl Philipp Emanuel Bach"
	static let composerPrefixed = #/(?<composer>[^:,\d"]+?):\s+(?<rest>.+)/#
	static let partOfWork = #/(?i)(?:Act|Akt|Scene|Szene|Part|Teil|Book|Buch)\b/#
	/// Splits at the first colon followed by a space, so the movement may contain more of them, and "Hob. XVI:52" stays whole
	static let colonSeparated = #/(?<work>.+?)\s*:\s+(?<movement>.+)/#
	static let dashSeparated = #/(?<work>.+?)\s+[-–—]\s+(?<movement>.+)/#
	/// Op. 67, BWV 988, K. 626, D. 960, Hob. XVI:52, …
	static let catalogueNumber = #/\b(?:Op\.|Opus|BWV|KV|K\.|D\.|Hob\.|HWV|RV|WoO|TWV|BuxWV|Sz\.|TrV|S\.|L\.)\s*[0-9IVX]/#
	static let workForm = #/(?i)\b(?:Symphon(?:y|ie)|Concerto|Sonat(?:a|e)|Suite|Quartet|Quintet|Trio|Mass|Messe|Requiem|Variations|Cantata|Oratorio|Partita|Nocturne|Prelude|Fugue|Serenade|Divertimento|Act|Akt)\b/#
	/// "I. Allegro", "2. Adagio", "IV) Finale"
	static let numberedMovement = #/(?:[IVXLC]+|\d+)[.)]\s/#
	static let namedMovement = #/(?i)(?:(?:No|Nr|Var|Act|Akt|Scene|Szene)\.?\s*(?:\d|[IVX]+\b)|(?:Aria|Recitative|Recitativo|Chorus|Chorale|Coro|Duet|Finale|Overture|Ouverture)\b)/#
}

extension Track {
	var classicalTitle: ClassicalTitle? {
		ClassicalTitle(parsing: title)
	}
}

/// Consecutive tracks of the same work on the same album, or a single track that isn't part of one
struct WorkGroup {
	/// Only set for two or more movements in a row
	let work: String?
	let composer: String?
	let range: Range<Int>
	/// The movement titles, by position in `range`
	let movements: [String]
}

extension Array<Track> {
	func groupedByWork() -> [WorkGroup] {
		let titles = map(\.classicalTitle)
		var groups: [WorkGroup] = []
		var start = startIndex
		while start < endIndex {
			var end = start + 1
			if let title = titles[start] {
				while end < endIndex, case let next? = titles[end], next.work == title.work, next.composer == title.composer, self[end].album.id == self[start].album.id {
					end += 1
				}
			}
			let range = start..<end
			switch (titles[start], range.count) {
			case let (title?, count) where count > 1:
				groups.append(WorkGroup(work: title.work, composer: title.composer, range: range, movements: titles[range].compactMap { $0?.movement }))
			default:
				groups.append(WorkGroup(work: nil, composer: nil, range: range, movements: []))
			}
			start = end
		}
		return groups
	}
	
	/// Shuffles whole works, keeping their movements together and in order.
	/// Movements that continue the work of `current` stay in front, so a work that is playing isn't cut off.
	func shuffledByWork(continuing current: Track?) -> [Track] {
		var groups = groupedByWork().map { Array(self[$0.range]) }
		var leading: [Track] = []
		if let current, let work = current.classicalTitle?.work,
		   let first = groups.first,
		   first.allSatisfy({ $0.album.id == current.album.id && $0.classicalTitle?.work == work }) {
			leading = groups.removeFirst()
		}
		return leading + groups.shuffled().joined()
	}
}
