import Foundation
import Network
import OSLog
import SonosKit

nonisolated private let logger = Logger(category: "SonosAudioServer")

/// Lightweight local HTTP/1.1 server that serves cached or offline audio files to Sonos speakers
/// on the LAN, with HTTP Range support for seeking and format MIME types.
nonisolated final class SonosAudioServer: @unchecked Sendable {
	private struct HostedFile {
		let fileURL: URL
		let mimeType: String
	}

	private let queue = DispatchQueue(label: "org.rcex.Tondal.SonosAudioServer")
	private var listener: NWListener?
	private var port: UInt16 = 0
	private var hostedFiles: [String: HostedFile] = [:]
	private var tokenOrder: [String] = []
	private let maxHostedFiles = 8
	private static let eventPrefix = "/event/"
	/// Called off the main thread with the ID of the group whose playback changed
	private var onEvent: (@Sendable (String) -> Void)?

	/// Ensures the listener is running and returns a LAN-reachable HTTP URL for `fileURL`.
	func host(fileURL: URL, pathExtension: String) throws -> URL {
		try ensureStarted()

		guard let ip = Discovery.localIPv4() else {
			throw SonosError.invalid("Unable to determine local IPv4 address for Sonos streaming.")
		}

		let ext = pathExtension.isEmpty ? fileURL.pathExtension.lowercased() : pathExtension.lowercased()
		let safeExt = ext.isEmpty ? "flac" : ext
		let token = "\(UUID().uuidString.lowercased()).\(safeExt)"
		let entry = HostedFile(fileURL: fileURL, mimeType: Self.mimeType(for: safeExt))

		let assignedPort: UInt16 = queue.sync {
			hostedFiles[token] = entry
			tokenOrder.append(token)
			while tokenOrder.count > maxHostedFiles {
				let old = tokenOrder.removeFirst()
				hostedFiles.removeValue(forKey: old)
			}
			return port
		}

		guard assignedPort != 0,
			  let url = URL(string: "http://\(ip):\(assignedPort)/audio/\(token)") else {
			throw SonosError.invalid("Failed to construct local Sonos stream URL.")
		}
		return url
	}

	func setEventHandler(_ onEvent: @escaping @Sendable (String) -> Void) {
		queue.sync { self.onEvent = onEvent }
	}

	/// Where a speaker sends the events of the group
	func eventURL(for groupID: String) throws -> URL {
		try ensureStarted()
		guard let ip = Discovery.localIPv4(),
			  let url = URL(string: "http://\(ip):\(queue.sync { port })\(Self.eventPrefix)\(groupID)") else {
			throw SonosError.invalid("Failed to construct local Sonos event URL.")
		}
		return url
	}

	/// Whether the URL is from an earlier launch, so speakers can't play it anymore. Not for one of another Mac, which may still run.
	func isDead(_ uri: String) -> Bool {
		Self.isHosted(uri) && !isServing(uri)
	}

	func isServing(_ uri: String) -> Bool {
		guard Self.isHosted(uri), let url = URL(string: uri) else { return false }
		return queue.sync { url.port == Int(port) && hostedFiles[url.lastPathComponent] != nil }
	}

	private static func isHosted(_ uri: String) -> Bool {
		guard let url = URL(string: uri), url.scheme == "http", url.host() == Discovery.localIPv4(),
			  url.deletingLastPathComponent().lastPathComponent == "audio",
			  UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil else { return false }
		return true
	}

	private func ensureStarted() throws {
		final class ErrorBox: @unchecked Sendable {
			var error: Error?
		}
		let startErrorBox = ErrorBox()
		let alreadyRunning: Bool = queue.sync { listener != nil && port != 0 }
		if alreadyRunning { return }

		let semaphore = DispatchSemaphore(value: 0)
		let params = NWParameters.tcp
		params.allowLocalEndpointReuse = true

		let newListener = try NWListener(using: params, on: .any)
		newListener.stateUpdateHandler = { [weak self] state in
			guard let self else { return }
			switch state {
			case .ready:
				let boundPort = newListener.port?.rawValue ?? 0
				self.port = boundPort
				logger.info("SonosAudioServer listening on port \(boundPort)")
				semaphore.signal()
			case .failed(let error):
				logger.error("SonosAudioServer failed: \(error.localizedDescription)")
				startErrorBox.error = error
				semaphore.signal()
			default:
				break
			}
		}

		newListener.newConnectionHandler = { [weak self] connection in
			self?.handle(connection: connection)
		}

		queue.sync {
			self.listener = newListener
		}
		newListener.start(queue: queue)
		_ = semaphore.wait(timeout: .now() + 3)

		if let startError = startErrorBox.error {
			throw startError
		}
		let boundPort = queue.sync { port }
		if boundPort == 0 {
			throw SonosError.timeout("Timed out starting local HTTP audio server.")
		}
	}

	private func handle(connection: NWConnection) {
		connection.start(queue: queue)
		receiveRequest(on: connection, buffer: Data())
	}

	private func receiveRequest(on connection: NWConnection, buffer: Data) {
		connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
			guard let self else {
				connection.cancel()
				return
			}
			if let error {
				logger.debug("SonosAudioServer receive error: \(error.localizedDescription)")
				connection.cancel()
				return
			}

			var accumulated = buffer
			if let data {
				accumulated.append(data)
			}

			if let headerEnd = accumulated.range(of: Data("\r\n\r\n".utf8)) {
				let headerData = accumulated[..<headerEnd.lowerBound]
				if headerData.starts(with: Data("NOTIFY ".utf8)) {
					self.receiveEvent(headerData, receivedCount: accumulated.count - headerEnd.upperBound, on: connection)
				} else {
					self.respond(to: headerData, on: connection)
				}
				return
			}

			if isComplete || accumulated.count > 65_536 {
				connection.cancel()
				return
			}
			self.receiveRequest(on: connection, buffer: accumulated)
		}
	}

	/// The event's content doesn't matter, as the group is asked for its state then, but the speaker wants it to be read
	private func receiveEvent(_ headerData: Data, receivedCount: Int, on connection: NWConnection) {
		let lines = String(decoding: headerData, as: UTF8.self).components(separatedBy: "\r\n")
		let length = lines.first { $0.lowercased().hasPrefix("content-length:") }
			.flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
		let path = lines.first?.split(separator: " ").dropFirst().first ?? ""
		
		@Sendable func finish() {
			sendSimpleResponse(status: "200 OK", on: connection)
			if path.hasPrefix(Self.eventPrefix) {
				onEvent?(String(path.dropFirst(Self.eventPrefix.count)))
			}
		}
		@Sendable func receive(remaining: Int) {
			guard remaining > 0 else {
				finish()
				return
			}
			connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
				let count = data?.count ?? 0
				if isComplete || error != nil || count == 0 {
					finish()
				} else {
					receive(remaining: remaining - count)
				}
			}
		}
		receive(remaining: length - receivedCount)
	}

	private func respond(to headerData: Data, on connection: NWConnection) {
		guard let requestText = String(data: headerData, encoding: .utf8) else {
			sendSimpleResponse(status: "400 Bad Request", on: connection)
			return
		}

		let lines = requestText.components(separatedBy: "\r\n")
		guard let requestLine = lines.first else {
			sendSimpleResponse(status: "400 Bad Request", on: connection)
			return
		}

		let parts = requestLine.split(separator: " ")
		guard parts.count >= 2 else {
			sendSimpleResponse(status: "400 Bad Request", on: connection)
			return
		}

		let method = String(parts[0]).uppercased()
		let rawPath = String(parts[1])
		guard method == "GET" || method == "HEAD" else {
			sendSimpleResponse(status: "405 Method Not Allowed", on: connection)
			return
		}

		let pathOnly = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawPath
		let prefix = "/audio/"
		guard pathOnly.hasPrefix(prefix) else {
			sendSimpleResponse(status: "404 Not Found", on: connection)
			return
		}
		guard let hosted = hostedFiles[String(pathOnly.dropFirst(prefix.count))] else {
			sendSimpleResponse(status: "404 Not Found", on: connection)
			return
		}

		guard let attributes = try? FileManager.default.attributesOfItem(atPath: hosted.fileURL.path),
			  let fileSize = (attributes[.size] as? NSNumber)?.int64Value,
			  fileSize > 0 else {
			sendSimpleResponse(status: "404 Not Found", on: connection)
			return
		}

		let rangeHeader = lines.dropFirst().first { $0.lowercased().hasPrefix("range:") }
		var startByte: Int64 = 0
		var endByte: Int64 = fileSize - 1
		var isPartial = false

		if let rangeHeader,
		   let rangeSpec = rangeHeader.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces),
		   rangeSpec.lowercased().hasPrefix("bytes=") {
			let spec = String(rangeSpec.dropFirst("bytes=".count))
			let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
			if bounds.count == 2 {
				if let s = Int64(bounds[0]) {
					startByte = max(0, min(s, fileSize - 1))
					if let e = Int64(bounds[1]) {
						endByte = max(startByte, min(e, fileSize - 1))
					} else {
						endByte = fileSize - 1
					}
					isPartial = true
				} else if let suffix = Int64(bounds[1]), suffix > 0 {
					startByte = max(0, fileSize - suffix)
					endByte = fileSize - 1
					isPartial = true
				}
			}
		}

		let contentLength = endByte - startByte + 1
		var headers = [
			isPartial ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK",
			"Content-Type: \(hosted.mimeType)",
			"Accept-Ranges: bytes",
			"Content-Length: \(contentLength)",
			"Connection: close"
		]
		if isPartial {
			headers.append("Content-Range: bytes \(startByte)-\(endByte)/\(fileSize)")
		}
		let headerBytes = Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8)

		if method == "HEAD" {
			connection.send(content: headerBytes, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
				connection.cancel()
			})
			return
		}

		guard let handle = try? FileHandle(forReadingFrom: hosted.fileURL) else {
			sendSimpleResponse(status: "500 Internal Server Error", on: connection)
			return
		}

		do {
			try handle.seek(toOffset: UInt64(startByte))
		} catch {
			try? handle.close()
			sendSimpleResponse(status: "500 Internal Server Error", on: connection)
			return
		}

		connection.send(content: headerBytes, completion: .contentProcessed { [weak self] error in
			if error != nil {
				try? handle.close()
				connection.cancel()
				return
			}
			self?.streamChunks(from: handle, remaining: contentLength, on: connection)
		})
	}

	private func streamChunks(from handle: FileHandle, remaining: Int64, on connection: NWConnection) {
		guard remaining > 0 else {
			try? handle.close()
			connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
				connection.cancel()
			})
			return
		}

		let chunkSize = Int(min(remaining, 131_072))
		let data: Data
		do {
			data = try handle.read(upToCount: chunkSize) ?? Data()
		} catch {
			try? handle.close()
			connection.cancel()
			return
		}

		guard !data.isEmpty else {
			try? handle.close()
			connection.cancel()
			return
		}

		let nextRemaining = remaining - Int64(data.count)
		let isFinal = nextRemaining <= 0
		connection.send(
			content: data,
			contentContext: isFinal ? .finalMessage : .defaultMessage,
			isComplete: isFinal,
			completion: .contentProcessed { [weak self] error in
				if error != nil || isFinal {
					try? handle.close()
					connection.cancel()
					return
				}
				self?.streamChunks(from: handle, remaining: nextRemaining, on: connection)
			}
		)
	}

	private func sendSimpleResponse(status: String, on connection: NWConnection) {
		let response = Data("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
		connection.send(content: response, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
			connection.cancel()
		})
	}

	static func mimeType(for ext: String) -> String {
		switch ext.lowercased() {
		case "flac": return "audio/flac"
		case "m4a", "mp4", "alac": return "audio/mp4"
		case "mp3": return "audio/mpeg"
		case "wav": return "audio/wav"
		case "aac": return "audio/aac"
		default: return "application/octet-stream"
		}
	}
}
