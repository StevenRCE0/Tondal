import AVFoundation

/// A minute of silence, which gives a group with an empty queue something to play
nonisolated enum SonosSilence {
	private static let result = Result { try write() }
	
	@concurrent static func fileURL() async throws -> URL {
		try result.get()
	}
	
	private static func write() throws -> URL {
		let url = FileManager.default.temporaryDirectory.appending(path: "SonosSilence.flac")
		let file = try AVAudioFile(forWriting: url, settings: [
			AVFormatIDKey: kAudioFormatFLAC,
			AVSampleRateKey: 44_100,
			AVNumberOfChannelsKey: 2,
			AVLinearPCMBitDepthKey: 16
		], commonFormat: .pcmFormatInt16, interleaved: true)
		let tenSeconds: AVAudioFrameCount = 441_000
		guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: tenSeconds) else {
			throw CocoaError(.fileWriteUnknown)
		}
		buffer.frameLength = tenSeconds
		for _ in 0..<6 {
			try file.write(from: buffer)
		}
		file.close()
		return url
	}
}
