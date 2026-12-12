import Foundation
@preconcurrency import NeteaseCloudMusicAPI
import OSLog

private let logger = Logger(category: "NeteaseStreamingService")

/// NetEase Cloud Music through NeteaseCloudMusicAPI-Swift, which signs and sends the requests of NetEase's own apps.
/// Experimental: the app logs in and keeps the account, but can't browse or play it yet.
/// The SDK's "unblock" feature, which looks for tracks NetEase can't stream on third-party sources, stays off.
final class NeteaseStreamingService: StreamingService {
	static let descriptor = StreamingProviderDescriptor(
		id: .netease,
		displayName: "NetEase Cloud Music",
		iconSystemName: "cloud",
		capabilities: [.library, .libraryEditing, .playlistEditing, .mixes, .radio, .lyrics, .artistBios],
		qualities: AudioQualityTier.allCases,
		loginMethods: [.qrCode],
		isExperimental: true
	)

	var descriptor: StreamingProviderDescriptor {
		Self.descriptor
	}

	/// Holds the login as cookies. Replaced on logout, as cookies can't be removed from it.
	private(set) var client = NCMClient()
	let credentials: AccountCredentials
	/// The logged-in user, known once ``account()`` ran or from the stored login
	var userID: Int?
	var lastCredentialRefresh: Date?

	enum CredentialName {
		static let cookies = "cookies"
		static let userID = "userID"
	}

	init(credentials: AccountCredentials) {
		self.credentials = credentials
	}

	func resetClient() {
		client = NCMClient()
		userID = nil
		lastCredentialRefresh = nil
	}

	func intValue(of id: MediaID, kind: MediaKind) throws -> Int {
		guard let value = Int(try ownValue(of: id, kind: kind)) else {
			throw StreamingServiceError.foreignID(id)
		}
		return value
	}

	func requireUserID() async throws -> Int {
		if let userID {
			return userID
		}
		_ = try await account()
		return try userID.orThrow(.notLoggedIn)
	}

	// MARK: - Requests

	/// Runs one request and checks NetEase's own result code, which it also sends with HTTP status 200
	@discardableResult
	func call(_ request: () async throws -> APIResponse) async throws -> [String: Any] {
		let response: APIResponse
		do {
			response = try await request()
		} catch {
			throw Self.streamingError(error)
		}
		if let code = response.body["code"] as? Int, code != 200 {
			logger.error("NetEase answered with code \(code, privacy: .public)")
			throw code == 301 ? StreamingServiceError.notLoggedIn : StreamingServiceError.requestFailed
		}
		return response.body
	}

	func call<Answer: Decodable>(_ type: Answer.Type, _ request: () async throws -> APIResponse) async throws -> Answer {
		let body = try await call(request)
		do {
			let data = try JSONSerialization.data(withJSONObject: body)
			return try JSONDecoder().decode(Answer.self, from: data)
		} catch {
			logger.error("Couldn't read NetEase's answer as \(String(describing: Answer.self), privacy: .public): \(error, privacy: .public)")
			throw StreamingServiceError.requestFailed
		}
	}

	static func streamingError(_ error: any Error) -> any Error {
		switch error {
		case let error as StreamingServiceError:
			error
		case let NCMError.apiError(code, _) where code == 301:
			StreamingServiceError.notLoggedIn
		case let NCMError.networkError(statusCode, _) where statusCode < 0:
			StreamingServiceError.network(underlying: error)
		case let error as URLError:
			StreamingServiceError.network(underlying: error)
		case is CancellationError:
			error
		default:
			StreamingServiceError.requestFailed
		}
	}

	// MARK: - Songs

	/// Song details as tracks in the order of `ids`. NetEase answers at most a few hundred per request.
	func tracks(ids: [Int], datesAdded: [Int: Date] = [:]) async throws -> [MediaTrack] {
		var byID: [Int: MediaTrack] = [:]
		for start in stride(from: 0, to: ids.count, by: 500) {
			let chunk = Array(ids[start..<min(start + 500, ids.count)])
			let answer = try await call(NeteaseSongsAnswer.self) { try await client.songDetail(ids: chunk) }
			for track in answer.tracks {
				if let id = Int(track.id.value) {
					byID[id] = track
				}
			}
		}
		return ids.compactMap { id in
			guard var track = byID[id] else { return nil }
			track.dateAdded = datesAdded[id]
			return track
		}
	}

	/// The IDs of the playlist's tracks in order, with when each was added
	func playlistTrackReferences(_ playlistID: Int) async throws -> [NeteaseTrackReference] {
		try await call(NeteasePlaylistAnswer.self) { try await client.playlistDetail(id: playlistID) }.playlist.trackIds ?? []
	}
}
