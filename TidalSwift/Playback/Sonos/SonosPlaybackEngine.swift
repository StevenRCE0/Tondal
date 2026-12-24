import Foundation
import OSLog
import SonosKit

private let logger = Logger(category: "SonosPlaybackEngine")

struct SonosPositionSnapshot: Sendable {
	let relTime: Double
	let duration: Double
	let transportState: String
	let trackURI: String
}

/// Drives UPnP AVTransport and RenderingControl on a Sonos coordinator, hosting local/cached
/// track files over `SonosAudioServer`.
final class SonosPlaybackEngine: @unchecked Sendable {
	private let client = SOAPClient(timeout: 8)
	private let audioServer = SonosAudioServer()

	/// Replaces the group's queue with the item, and returns the URL it plays from
	func load(_ item: SonosItem, on group: SonosGroupTarget) async throws -> URL {
		// Fails if the queue is empty already
		_ = try? await client.call(group.coordinatorIP, .avTransport, "RemoveAllTracksFromQueue", [("InstanceID", "0")])
		let (streamURL, trackNumber) = try await enqueue(item, at: 1, on: group)
		try await selectQueue("x-rincon-queue:\(group.id)#0", on: group)
		try? await seek(toTrack: trackNumber, on: group)
		// The app shuffles and repeats itself
		_ = try? await client.call(group.coordinatorIP, .avTransport, "SetPlayMode", [
			("InstanceID", "0"),
			("NewPlayMode", "NORMAL")
		])
		logger.info("Loaded \(item.metadata.title) on Sonos group \(group.displayName) via \(streamURL.absoluteString)")
		return streamURL
	}

	/// The title of what the group plays, whoever put it there
	func currentTitle(on group: SonosGroupTarget) async throws -> String {
		try await client.nowPlaying(group.coordinatorIP).title
	}

	/// Whether the URL is the app's, and can be played
	func isServing(_ uri: String) -> Bool {
		audioServer.isServing(uri)
	}

	/// Whether the URL is the app's, but from an earlier launch, so the group can't play it anymore
	func isDead(_ uri: String) -> Bool {
		audioServer.isDead(uri)
	}

	/// Puts a silent track first in the group's queue and pauses it, so that the group has something to press play on.
	/// Only if its queue is empty, or it's at a dead track of the app. Returns the track's URL, and `nil` if the group has something else.
	func offerPlaceholder(on group: SonosGroupTarget) async throws -> URL? {
		let ip = group.coordinatorIP
		let queueURI = "x-rincon-queue:\(group.id)#0"
		var media = try await client.call(ip, .avTransport, "GetMediaInfo", [("InstanceID", "0")])
		if (media["CurrentURI"] ?? "").isEmpty {
			// The number of tracks is only known once the group is at its queue
			try await selectQueue(queueURI, on: group)
			media = try await client.call(ip, .avTransport, "GetMediaInfo", [("InstanceID", "0")])
		}
		guard media["CurrentURI"]?.hasPrefix("x-rincon-queue:") == true else { return nil }
		if media["NrTracks"].flatMap(Int.init) != 0 {
			let position = try await client.call(ip, .avTransport, "GetPositionInfo", [("InstanceID", "0")])
			guard let uri = position["TrackURI"], isDead(uri), let track = position["Track"].flatMap(Int.init), track > 0 else { return nil }
			// Otherwise one more would pile up with every launch
			try await removeTracks(from: track, count: 1, on: group)
		}

		let silence = try await SonosSilence.fileURL()
		let (url, trackNumber) = try await enqueue(silence, pathExtension: silence.pathExtension, metadata: .placeholder, at: 1, on: group)
		try await selectQueue(queueURI, on: group)
		try? await seek(toTrack: trackNumber, on: group)
		try await play(on: group)
		// Fails until the group has started
		for _ in 0..<10 {
			do {
				try await pause(on: group)
				return url
			} catch {
				try? await Task.sleep(for: .milliseconds(200))
			}
		}
		try await stop(on: group)
		return url
	}

	/// Takes the silent track out again, unless the group went on to something else
	func removePlaceholder(_ url: URL, on group: SonosGroupTarget) async throws {
		guard let (track, _) = try await currentTrack(at: url, on: group) else { return }
		try await removeTracks(from: track, count: 1, on: group)
	}

	private func selectQueue(_ queueURI: String, on group: SonosGroupTarget) async throws {
		_ = try await client.call(group.coordinatorIP, .avTransport, "SetAVTransportURI", [
			("InstanceID", "0"),
			("CurrentURI", queueURI),
			("CurrentURIMetaData", "")
		])
	}

	/// Replaces everything after the current track, and drops what's before the previous one.
	/// Returns the current track's new number in the queue, and `nil` if the group isn't at that track.
	func setNext(_ item: SonosItem?, after streamURL: URL, keepsPrevious: Bool, on group: SonosGroupTarget) async throws -> (url: URL?, trackNumber: Int)? {
		guard let (track, trackCount) = try await currentTrack(at: streamURL, on: group) else { return nil }
		if trackCount > track {
			try await removeTracks(from: track + 1, count: trackCount - track, on: group)
		}
		let extraCount = max(track - (keepsPrevious ? 2 : 1), 0)
		if extraCount > 0 {
			try await removeTracks(from: 1, count: extraCount, on: group)
		}
		let url = try await item.asyncMap { try await enqueue($0, at: 0, on: group).url }
		return (url, track - extraCount)
	}

	/// Replaces everything before the current track. Returns the current track's new number in the queue, and `nil` if the group isn't at that track.
	func setPrevious(_ item: SonosItem?, before streamURL: URL, on group: SonosGroupTarget) async throws -> (url: URL?, trackNumber: Int)? {
		guard let (track, _) = try await currentTrack(at: streamURL, on: group) else { return nil }
		if track > 1 {
			try await removeTracks(from: 1, count: track - 1, on: group)
		}
		let url = try await item.asyncMap { try await enqueue($0, at: 1, on: group).url }
		return (url, item == nil ? 1 : 2)
	}

	private func currentTrack(at streamURL: URL, on group: SonosGroupTarget) async throws -> (number: Int, trackCount: Int)? {
		let ip = group.coordinatorIP
		let position = try await client.call(ip, .avTransport, "GetPositionInfo", [("InstanceID", "0")])
		guard position["TrackURI"]?.contains(streamURL.lastPathComponent) == true,
			  let track = position["Track"].flatMap(Int.init), track > 0 else { return nil }
		let media = try await client.call(ip, .avTransport, "GetMediaInfo", [("InstanceID", "0")])
		return (track, media["NrTracks"].flatMap(Int.init) ?? track)
	}

	/// - Parameter position: The number the track gets in the queue, 0 for the end
	private func enqueue(_ item: SonosItem, at position: Int, on group: SonosGroupTarget) async throws -> (url: URL, trackNumber: Int) {
		try await enqueue(item.fileURL, pathExtension: item.pathExtension, metadata: item.metadata, at: position, on: group)
	}

	/// - Parameter position: The number the track gets in the queue, 0 for the end
	private func enqueue(
		_ fileURL: URL,
		pathExtension: String,
		metadata: SonosTrackMetadata,
		at position: Int,
		on group: SonosGroupTarget
	) async throws -> (url: URL, trackNumber: Int) {
		let url = try audioServer.host(fileURL: fileURL, pathExtension: pathExtension)
		let mimeType = SonosAudioServer.mimeType(for: pathExtension.isEmpty ? fileURL.pathExtension : pathExtension)
		let response = try await client.call(group.coordinatorIP, .avTransport, "AddURIToQueue", [
			("InstanceID", "0"),
			("EnqueuedURI", url.absoluteString),
			("EnqueuedURIMetaData", Self.didlLiteMetadata(uri: url.absoluteString, mimeType: mimeType, metadata: metadata)),
			("DesiredFirstTrackNumberEnqueued", String(position)),
			("EnqueueAsNext", "0")
		])
		return (url, response["FirstTrackNumberEnqueued"].flatMap(Int.init) ?? max(position, 1))
	}

	private func removeTracks(from index: Int, count: Int, on group: SonosGroupTarget) async throws {
		_ = try await client.call(group.coordinatorIP, .avTransport, "RemoveTrackRangeFromQueue", [
			("InstanceID", "0"),
			("UpdateID", "0"),
			("StartingIndex", String(index)),
			("NumberOfTracks", String(count))
		])
	}

	func seek(toTrack number: Int, on group: SonosGroupTarget) async throws {
		_ = try await client.call(group.coordinatorIP, .avTransport, "Seek", [
			("InstanceID", "0"),
			("Unit", "TRACK_NR"),
			("Target", String(number))
		])
	}

	func play(on group: SonosGroupTarget) async throws {
		try await client.play(group.coordinatorIP)
	}

	func pause(on group: SonosGroupTarget) async throws {
		try await client.pause(group.coordinatorIP)
	}

	func stop(on group: SonosGroupTarget) async throws {
		_ = try await client.call(group.coordinatorIP, .avTransport, "Stop", [("InstanceID", "0")])
	}

	func seek(to seconds: Double, on group: SonosGroupTarget) async throws {
		let target = Self.formatTime(max(0, seconds))
		_ = try await client.call(group.coordinatorIP, .avTransport, "Seek", [
			("InstanceID", "0"),
			("Unit", "REL_TIME"),
			("Target", target)
		])
	}

	func positionSnapshot(on group: SonosGroupTarget) async throws -> SonosPositionSnapshot {
		async let pos = client.call(group.coordinatorIP, .avTransport, "GetPositionInfo", [("InstanceID", "0")])
		async let transport = client.call(group.coordinatorIP, .avTransport, "GetTransportInfo", [("InstanceID", "0")])
		let (p, t) = try await (pos, transport)
		return SonosPositionSnapshot(
			relTime: Self.parseTime(p["RelTime"]),
			duration: Self.parseTime(p["TrackDuration"]),
			transportState: t["CurrentTransportState"] ?? "",
			trackURI: p["TrackURI"] ?? ""
		)
	}

	// MARK: - Events

	func setEventHandler(_ onEvent: @escaping @Sendable (String) -> Void) {
		audioServer.setEventHandler(onEvent)
	}

	/// Has the group's coordinator send events of its playback for a few minutes. Returns the subscription's ID.
	func subscribe(to groupID: String, at ip: String, renewing subscriptionID: String?) async throws -> String {
		var headers = ["TIMEOUT": "Second-300"]
		if let subscriptionID {
			headers["SID"] = subscriptionID
		} else {
			headers["CALLBACK"] = "<\(try audioServer.eventURL(for: groupID).absoluteString)>"
			headers["NT"] = "upnp:event"
		}
		guard let id = try await sendEventRequest("SUBSCRIBE", to: ip, headers: headers).value(forHTTPHeaderField: "SID") else {
			throw URLError(.badServerResponse)
		}
		return id
	}

	func unsubscribe(_ subscriptionID: String, at ip: String) async {
		_ = try? await sendEventRequest("UNSUBSCRIBE", to: ip, headers: ["SID": subscriptionID])
	}

	private func sendEventRequest(_ method: String, to ip: String, headers: [String: String]) async throws -> HTTPURLResponse {
		guard let url = URL(string: "http://\(ip):\(SOAPClient.port)/MediaRenderer/AVTransport/Event") else {
			throw URLError(.badURL)
		}
		var request = URLRequest(url: url, timeoutInterval: 5)
		request.httpMethod = method
		request.allHTTPHeaderFields = headers
		guard let response = try await URLSession.shared.data(for: request).1 as? HTTPURLResponse, response.statusCode == 200 else {
			throw URLError(.badServerResponse)
		}
		return response
	}

	// MARK: - Helpers

	static func formatTime(_ seconds: Double) -> String {
		let total = max(0, Int(seconds.rounded(.down)))
		let h = total / 3600
		let m = (total % 3600) / 60
		let s = total % 60
		return String(format: "%d:%02d:%02d", h, m, s)
	}

	static func parseTime(_ text: String?) -> Double {
		guard let text, !text.isEmpty, text != "NOT_IMPLEMENTED" else { return 0 }
		let parts = text.split(separator: ":").compactMap { Double($0) }
		switch parts.count {
		case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
		case 2: return parts[0] * 60 + parts[1]
		case 1: return parts[0]
		default: return 0
		}
	}

	static func didlLiteMetadata(
		uri: String,
		mimeType: String,
		metadata: SonosTrackMetadata
	) -> String {
		func esc(_ s: String) -> String {
			s.replacingOccurrences(of: "&", with: "&amp;")
				.replacingOccurrences(of: "<", with: "&lt;")
				.replacingOccurrences(of: ">", with: "&gt;")
				.replacingOccurrences(of: "\"", with: "&quot;")
		}
		var artTag = ""
		if let artworkURL = metadata.artworkURL, artworkURL.scheme?.hasPrefix("http") == true {
			artTag = "<upnp:albumArtURI>\(esc(artworkURL.absoluteString))</upnp:albumArtURI>"
		}
		return """
		<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">\
		<item id="1" parentID="0" restricted="true">\
		<dc:title>\(esc(metadata.title))</dc:title>\
		<dc:creator>\(esc(metadata.artist))</dc:creator>\
		<upnp:album>\(esc(metadata.album))</upnp:album>\
		\(artTag)\
		<upnp:class>object.item.audioItem.musicTrack</upnp:class>\
		<res protocolInfo="http-get:*:\(esc(mimeType)):*">\(esc(uri))</res>\
		</item></DIDL-Lite>
		"""
	}
}

private extension Optional {
	func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
		guard let self else { return nil }
		return try await transform(self)
	}
}
