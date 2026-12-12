import AVFoundation
import Foundation

enum AudioExtractionError: LocalizedError {
    case noAudioTrack(String)
    case readerFailed(String)
    case sampleBufferUnavailable
    case unsupportedTimeline
    case recordingTooLong

    var errorDescription: String? {
        switch self {
        case let .noAudioTrack(name):
            return L.tr("audio.error.no_track", name)
        case let .readerFailed(reason):
            return L.tr("audio.error.reader_failed", reason)
        case .sampleBufferUnavailable:
            return L.tr("audio.error.sample_buffer")
        case .unsupportedTimeline:
            return L.tr("audio.error.timeline")
        case .recordingTooLong:
            return L.tr("audio.error.too_long")
        }
    }
}

/// Extracts a 16 kHz mono 16-bit PCM WAV for whisper.cpp.
///
/// Uses AVFoundation instead of `afconvert` because afconvert issues many small
/// random reads: on a network volume that collapses to a few MB/s, while the
/// AVAssetReader streams the interleaved file sequentially at link speed.
/// It also yields real progress, which afconvert cannot report.
struct AudioExtractor {
    static let sampleRate: Double = 16_000
    static let channelCount: Int = 1
    static let bitsPerSample: Int = 16

    /// A single, constant-rate segment can be aligned after decoding raw AAC.
    /// More complex edits are rendered directly from the source container.
    struct Timeline: Sendable {
        let sourceStart: Int64
        let targetStart: Int64
        let length: Int64

        var sourceEnd: Int64 { sourceStart + length }
    }

    static func singleSegmentTimeline(for input: URL) async throws -> Timeline? {
        let asset = AVURLAsset(url: input)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard tracks.count == 1, let track = tracks.first else { return nil }
        let segments = try await track.load(.segments).filter { !$0.isEmpty }
        guard segments.count == 1, let mapping = segments.first?.timeMapping,
              let sourceStart = frame(at: mapping.source.start), sourceStart >= 0,
              let targetStart = frame(at: mapping.target.start), targetStart >= 0,
              let sourceLength = frame(at: mapping.source.duration), sourceLength > 0,
              frame(at: mapping.target.duration) == sourceLength else { return nil }
        return Timeline(sourceStart: sourceStart, targetStart: targetStart, length: sourceLength)
    }

    private static let maxFrames = (Int64(UInt32.max) - 36) / 2

    private static func frame(at time: CMTime) -> Int64? {
        guard time.isNumeric else { return nil }
        let frameTime = time.convertScale(Int32(sampleRate), method: .roundHalfAwayFromZero)
        guard abs(frameTime.seconds) <= Double(maxFrames) / sampleRate else { return nil }
        return frameTime.value
    }

    /// - Parameter timeline: placement of decoded AAC on the original media timeline.
    func extract(
        input: URL,
        output: URL,
        timeline: Timeline? = nil,
        onProgress: (@Sendable (Double) async -> Void)? = nil
    ) async throws {
        let asset = AVURLAsset(url: input)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw AudioExtractionError.noAudioTrack(input.lastPathComponent)
        }

        let duration = try? await asset.load(.duration)
        let totalSeconds = duration.map(CMTimeGetSeconds) ?? 0
        let hasDuration = totalSeconds.isFinite && totalSeconds > 0
        if hasDuration, totalSeconds * Self.sampleRate > Double(Self.maxFrames) {
            throw AudioExtractionError.recordingTooLong
        }
        // A decoder can return the rest of the final AAC packet past an edit.
        // Bound the output by the container timeline as well as its sample PTS.
        let trackRange = try? await track.load(.timeRange)
        let containerEnd = [trackRange?.end, duration]
            .compactMap { $0.flatMap(Self.frame(at:)) }
            .filter { $0 > 0 }
            .min()
        let sourceLimit: Int64 = timeline?.sourceEnd ?? (containerEnd ?? Self.maxFrames)

        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: Self.channelCount,
            AVLinearPCMBitDepthKey: Self.bitsPerSample,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let outputSettings = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        outputSettings.alwaysCopiesSampleData = false
        guard reader.canAdd(outputSettings) else {
            throw AudioExtractionError.readerFailed("cannot add track output")
        }
        reader.add(outputSettings)
        guard reader.startReading() else {
            throw AudioExtractionError.readerFailed(reader.error?.localizedDescription ?? "startReading failed")
        }

        let fileManager = FileManager.default
        try? fileManager.removeItem(at: output)
        guard fileManager.createFile(atPath: output.path, contents: Self.wavHeader(dataByteCount: 0)) else {
            throw AudioExtractionError.readerFailed("cannot create \(output.lastPathComponent)")
        }
        var completed = false
        defer {
            if !completed {
                reader.cancelReading()
                try? fileManager.removeItem(at: output)
            }
        }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        try handle.seekToEnd()
        var writtenFrames: Int64 = 0
        var sourceEnd: Int64 = 0
        let silence = Data(count: 64 * 1024)

        while reader.status == .reading {
            try Task.checkCancellation()
            guard let sampleBuffer = outputSettings.copyNextSampleBuffer() else { break }
            defer { CMSampleBufferInvalidate(sampleBuffer) }
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let byteCount = CMBlockBufferGetDataLength(block)
            guard byteCount > 0 else { continue }
            guard let startFrame = Self.frame(at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer)),
                  byteCount.isMultiple(of: 2) else { throw AudioExtractionError.unsupportedTimeline }
            let endFrame = startFrame + Int64(byteCount / 2)
            sourceEnd = max(sourceEnd, endFrame)
            let rangeStart = max(startFrame, timeline?.sourceStart ?? 0)
            let rangeEnd = min(endFrame, sourceLimit)
            let offset = (timeline?.targetStart ?? 0) - (timeline?.sourceStart ?? 0)
            let targetStart = max(writtenFrames, rangeStart + offset)
            let targetEnd = rangeEnd + offset
            guard targetEnd <= Self.maxFrames, endFrame <= Self.maxFrames else {
                throw AudioExtractionError.recordingTooLong
            }
            if targetStart < targetEnd {
                // AVFoundation can emit some edit-list gaps as silence itself.
                // Frame positions prevent those samples from being added twice.
                var gapBytes = (targetStart - writtenFrames) * 2
                while gapBytes > 0 {
                    try Task.checkCancellation()
                    let bytes = Int(min(gapBytes, Int64(silence.count)))
                    try handle.write(contentsOf: silence.prefix(bytes))
                    gapBytes -= Int64(bytes)
                }
                let length = Int((targetEnd - targetStart) * 2)
                let sourceByteOffset = Int((targetStart - offset - startFrame) * 2)
                var data = Data(count: length)
                let status = data.withUnsafeMutableBytes { raw -> OSStatus in
                    guard let base = raw.baseAddress else { return -1 }
                    return CMBlockBufferCopyDataBytes(
                        block, atOffset: sourceByteOffset, dataLength: length, destination: base
                    )
                }
                guard status == kCMBlockBufferNoErr else { throw AudioExtractionError.sampleBufferUnavailable }
                try handle.write(contentsOf: data)
                writtenFrames = targetEnd
            }
            if hasDuration {
                await onProgress?(min(Double(sourceEnd) / (totalSeconds * Self.sampleRate), 0.999))
            }
        }

        try Task.checkCancellation()
        guard reader.status == .completed else {
            throw AudioExtractionError.readerFailed(reader.error?.localizedDescription ?? "reader status \(reader.status.rawValue)")
        }
        guard writtenFrames > 0 else { throw AudioExtractionError.readerFailed("no audio data") }
        if let timeline, sourceEnd < timeline.sourceEnd {
            throw AudioExtractionError.unsupportedTimeline
        }

        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: Self.wavHeader(dataByteCount: Int(writtenFrames * 2)))
        try handle.synchronize()
        completed = true
        await onProgress?(1)
    }

    /// Canonical 44-byte RIFF/WAVE header for 16 kHz mono 16-bit PCM.
    static func wavHeader(dataByteCount: Int) -> Data {
        let channels = UInt16(channelCount)
        let sampleRate = UInt32(Self.sampleRate)
        let bits = UInt16(bitsPerSample)
        let blockAlign = UInt16(channelCount * bitsPerSample / 8)
        let byteRate = sampleRate * UInt32(blockAlign)
        let dataSize = UInt32(max(0, dataByteCount))

        var header = Data()
        header.append(contentsOf: Array("RIFF".utf8))
        header.append(contentsOf: le32(36 &+ dataSize))
        header.append(contentsOf: Array("WAVE".utf8))
        header.append(contentsOf: Array("fmt ".utf8))
        header.append(contentsOf: le32(16))
        header.append(contentsOf: le16(1))            // PCM
        header.append(contentsOf: le16(channels))
        header.append(contentsOf: le32(sampleRate))
        header.append(contentsOf: le32(byteRate))
        header.append(contentsOf: le16(blockAlign))
        header.append(contentsOf: le16(bits))
        header.append(contentsOf: Array("data".utf8))
        header.append(contentsOf: le32(dataSize))
        return header
    }

    private static func le32(_ value: UInt32) -> [UInt8] {
        [
            UInt8(truncatingIfNeeded: value),
            UInt8(truncatingIfNeeded: value >> 8),
            UInt8(truncatingIfNeeded: value >> 16),
            UInt8(truncatingIfNeeded: value >> 24),
        ]
    }

    private static func le16(_ value: UInt16) -> [UInt8] {
        [
            UInt8(truncatingIfNeeded: value),
            UInt8(truncatingIfNeeded: value >> 8),
        ]
    }
}
