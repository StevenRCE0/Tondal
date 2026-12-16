import Foundation
import OSLog
import SonosKit

private let logger = Logger(category: "SonosPlaybackEngine")

struct SonosPositionSnapshot: Sendable {
	let relTime: Double
	let duration: Double
	let transportState: String
}

/// Drives UPnP AVTransport and RenderingControl on a Sonos coordinator, hosting local/cached
/// track files over `SonosAudioServer`.
final class SonosPlaybackEngine: @unchecked Sendable {
	private let client = SOAPClient(timeout: 8)
	private let audioServer = SonosAudioServer()

	func loadAndPlay(
		fileURL: URL,
		pathExtension: String,
		title: String,
		artist: String,
		album: String,
		artworkURL: URL?,
		on group: SonosGroupTarget,
		startPlaying: Bool
	) async throws {
		let streamURL = try audioServer.host(fileURL: fileURL, pathExtension: pathExtension)

		let mime = SonosAudioServer.mimeType(for: pathExtension.isEmpty ? fileURL.pathExtension : pathExtension)
		let metadata = Self.didlLiteMetadata(
			uri: streamURL.absoluteString,
			mimeType: mime,
			title: title,
			artist: artist,
			album: album,
			artworkURL: artworkURL
		)

		_ = try await client.call(group.coordinatorIP, .avTransport, "SetAVTransportURI", [
			("InstanceID", "0"),
			("CurrentURI", streamURL.absoluteString),
			("CurrentURIMetaData", metadata)
		])

		if startPlaying {
			try await client.play(group.coordinatorIP)
		}
		logger.info("Loaded \(title) on Sonos group \(group.displayName) via \(streamURL.absoluteString)")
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
			transportState: t["CurrentTransportState"] ?? ""
		)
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
		title: String,
		artist: String,
		album: String,
		artworkURL: URL?
	) -> String {
		func esc(_ s: String) -> String {
			s.replacingOccurrences(of: "&", with: "&amp;")
				.replacingOccurrences(of: "<", with: "&lt;")
				.replacingOccurrences(of: ">", with: "&gt;")
				.replacingOccurrences(of: "\"", with: "&quot;")
		}
		var artTag = ""
		if let artworkURL, artworkURL.scheme?.hasPrefix("http") == true {
			artTag = "<upnp:albumArtURI>\(esc(artworkURL.absoluteString))</upnp:albumArtURI>"
		}
		return """
		<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">\
		<item id="1" parentID="0" restricted="true">\
		<dc:title>\(esc(title))</dc:title>\
		<dc:creator>\(esc(artist))</dc:creator>\
		<upnp:album>\(esc(album))</upnp:album>\
		\(artTag)\
		<upnp:class>object.item.audioItem.musicTrack</upnp:class>\
		<res protocolInfo="http-get:*:\(esc(mimeType)):*">\(esc(uri))</res>\
		</item></DIDL-Lite>
		"""
	}
}
