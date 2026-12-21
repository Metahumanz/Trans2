import Foundation
import TranscribeCpp

/// Local Qwen3-ASR transcription through transcribe.cpp.
///
/// Qwen3-ASR itself returns text without usable timestamps for the GGUF
/// weights used here. We therefore run the already-bundled Silero VAD first,
/// group its speech spans into subtitle-sized cues, and transcribe each cue
/// independently. The cue boundaries become the SRT timestamps.
struct QwenTranscriptionService {
    struct Cue: Sendable, Equatable {
        let start: Double
        let end: Double
        let text: String
    }

    private let audioPreparer = TranscriptionService()
    private let sampleRate = 16_000

    func transcribeBatch(
        inputs: [BatchTranscriptionInput],
        qwenModelPath: String,
        vadModelPath: String,
        vadSettings: VADSettings,
        formats: Set<OutputFormat>,
        sourceLanguage: String,
        onInputStageChange: @escaping @Sendable (Int, TranscriptionStage) async -> Void,
        onInputAudioProgress: (@Sendable (Int, Double) async -> Void)? = nil,
        onInputFailure: (@Sendable (Int, String) async -> Void)? = nil,
        onStageChange: @escaping @Sendable (TranscriptionStage) async -> Void,
        onLog: @escaping @Sendable (String) async -> Void,
        onTranscriptionProgress: @escaping @Sendable (Double) async -> Void,
        onSegment: (@Sendable (TranscriptSegment) async -> Void)? = nil
    ) async throws -> [TranscriptionReport] {
        guard !inputs.isEmpty else { return [] }

        let startedAt = Date()
        let runLog = try? TranscriptionRunLog()
        if let runLog {
            await onLog(L.tr("log.diagnostic_file", runLog.url.path))
        } else {
            await onLog(L.tr("log.diagnostic_unavailable"))
        }

        let outputPrefixes = await TranscriptionService.uniqueOutputPrefixes(for: inputs, formats: formats) { name in
            await onLog(L.tr("log.output_renamed", name))
        }
        let fileManager = FileManager.default
        var temporaryPaths: [URL] = []
        defer {
            for url in temporaryPaths {
                try? fileManager.removeItem(at: url)
            }
        }

        var reports = Array<TranscriptionReport?>(repeating: nil, count: inputs.count)
        var prepared: [(index: Int, wav: URL, stagedPrefix: URL, audioCommand: String)] = []

        for (index, input) in inputs.enumerated() {
            try Task.checkCancellation()
            await onInputStageChange(index, .preparing)
            await onLog(L.tr("transcription.prepare_file", input.inputURL.path))
            do {
                let directory = input.outputDirectory.appending(path: ".trans2-\(UUID().uuidString)")
                try fileManager.createDirectory(at: input.outputDirectory, withIntermediateDirectories: true)
                try fileManager.createDirectory(
                    at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
                )
                let wav = OutputPaths.temporaryWAVURL(for: input.inputURL)
                temporaryPaths += [directory, wav]
                await onInputStageChange(index, .extractingAudio)
                let command = try await audioPreparer.prepareAudio(
                    input: input.inputURL,
                    wavURL: wav,
                    runLog: runLog,
                    onProgress: { fraction in await onInputAudioProgress?(index, fraction) },
                    onLog: onLog
                )
                prepared.append((
                    index,
                    wav,
                    directory.appending(path: outputPrefixes[index].lastPathComponent),
                    command
                ))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let failure = error.localizedDescription
                reports[index] = TranscriptionReport(
                    audioPreparationCommand: "", whisperCommand: "", outputFiles: [], failure: failure
                )
                await onInputFailure?(index, failure)
            }
        }

        guard !prepared.isEmpty else { return reports.compactMap { $0 } }

        await onStageChange(.transcribing)
        let modelName = URL(fileURLWithPath: qwenModelPath).lastPathComponent
        await onLog(L.tr("transcription.start_qwen", modelName))

        do {
            let vadModel = try Model(path: vadModelPath, options: ModelOptions(backend: .cpu))
            let qwenModel: Model
            do {
                qwenModel = try Model(path: qwenModelPath, options: ModelOptions(backend: .metal))
            } catch {
                await onLog(L.tr("log.qwen_metal_fallback", error.localizedDescription))
                qwenModel = try Model(path: qwenModelPath, options: ModelOptions(backend: .cpu))
            }
            let vadSession = try vadModel.vadSession()
            let session = try qwenModel.session()
            let vadOptions = Self.vadOptions(from: vadSettings)
            let supportedLanguages = (try? qwenModel.capabilities.languages) ?? []
            let languageHint: String? = {
                guard sourceLanguage != WhisperLanguage.autoCode else { return nil }
                guard supportedLanguages.isEmpty || supportedLanguages.contains(sourceLanguage) else { return nil }
                return sourceLanguage
            }()

            for (entryPosition, entry) in prepared.enumerated() {
                try Task.checkCancellation()
                let pcm = try WAVPCM16Reader.load(url: entry.wav)
                let vad = try await vadSession.run(pcm, options: vadOptions)
                let ranges = Self.cueRanges(
                    vadSegments: vad.segments,
                    totalSamples: pcm.count,
                    sampleRate: sampleRate,
                    paddingMs: vadSettings.speechPadMs,
                    maxGapMs: vadSettings.minSilenceDurationMs
                )
                var cues: [Cue] = []
                var detectedLanguage: String?

                for (cueIndex, range) in ranges.enumerated() {
                    try Task.checkCancellation()
                    let transcript = try await session.run(
                        Array(pcm[range.lowerBound..<range.upperBound]),
                        options: RunOptions(timestamps: .none, language: languageHint)
                    )
                    if let language = transcript.language, !language.isEmpty {
                        detectedLanguage = language
                    }
                    let text = Self.normalizedCueText(transcript.text)
                    if !text.isEmpty {
                        let cue = Cue(
                            start: Double(range.lowerBound) / Double(sampleRate),
                            end: Double(range.upperBound) / Double(sampleRate),
                            text: text
                        )
                        cues.append(cue)
                        await onSegment?(TranscriptSegment(
                            id: cueIndex,
                            start: cue.start,
                            end: cue.end,
                            text: cue.text
                        ))
                    }
                    let entryFraction = Double(cueIndex + 1) / Double(max(ranges.count, 1))
                    let batchFraction = (Double(entryPosition) + entryFraction) / Double(prepared.count)
                    await onTranscriptionProgress(batchFraction)
                }
                if ranges.isEmpty {
                    await onTranscriptionProgress(Double(entryPosition + 1) / Double(prepared.count))
                }
                await onLog(L.tr("log.qwen_cues", entry.index + 1, cues.count, ranges.count))

                var published: [URL] = []
                var failure: String?
                for output in OutputPaths.outputFiles(prefix: outputPrefixes[entry.index], formats: formats) {
                    let stagedFile = entry.stagedPrefix.appendingPathExtension(output.pathExtension)
                    do {
                        try Self.write(
                            cues: cues,
                            language: detectedLanguage,
                            format: output.pathExtension,
                            to: stagedFile
                        )
                        try OutputPaths.publish(stagedFile, to: output)
                        published.append(output)
                    } catch {
                        failure = failure ?? error.localizedDescription
                    }
                }
                reports[entry.index] = TranscriptionReport(
                    audioPreparationCommand: entry.audioCommand,
                    whisperCommand: "qwen3-asr \(modelName)",
                    outputFiles: published,
                    failure: failure
                )
                if let failure { await onInputFailure?(entry.index, failure) }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let failure = error.localizedDescription
            for entry in prepared where reports[entry.index] == nil {
                reports[entry.index] = TranscriptionReport(
                    audioPreparationCommand: entry.audioCommand,
                    whisperCommand: "qwen3-asr \(modelName)",
                    outputFiles: [],
                    failure: failure
                )
                await onInputFailure?(entry.index, failure)
            }
        }

        await onStageChange(.finished)
        await onLog(L.tr("transcription.batch_total_time", Date().timeIntervalSince(startedAt)))
        return reports.compactMap { $0 }
    }

    /// Merge adjacent VAD speech spans into subtitle cues. The defaults were
    /// tuned on the local 1.7B benchmark: 10 s maximum cue, 0.7 s maximum gap,
    /// and 100 ms padding on both sides without overlapping the next cue.
    static func vadOptions(from settings: VADSettings) -> VadOptions {
        VadOptions(
            threshold: settings.threshold,
            negThreshold: -1,
            minSpeechMs: Int32(clamping: settings.minSpeechDurationMs),
            minSilenceMs: Int32(clamping: settings.minSilenceDurationMs),
            speechPadMs: 0,
            maxSpeechMs: 0
        )
    }

    static func cueRanges(
        vadSegments: [VadSegment],
        totalSamples: Int,
        sampleRate: Int = 16_000,
        paddingMs: Int = 100,
        maxGapMs: Int = 700
    ) -> [Range<Int>] {
        cueRanges(
            speechRanges: vadSegments.map { (start: $0.startSample, end: $0.endSample) },
            totalSamples: totalSamples,
            sampleRate: sampleRate,
            paddingMs: paddingMs,
            maxGapMs: maxGapMs
        )
    }

    static func cueRanges(
        speechRanges: [(start: Int64, end: Int64)],
        totalSamples: Int,
        sampleRate: Int = 16_000,
        paddingMs: Int = 100,
        maxGapMs: Int = 700
    ) -> [Range<Int>] {
        let maxCueSamples = sampleRate * 10
        let maxGapSamples = Int(
            Double(sampleRate) * Double(max(0, maxGapMs)) / 1_000.0
        )
        var groups: [(Int, Int)] = []
        for segment in speechRanges {
            let start = max(0, min(totalSamples, Int(segment.start)))
            let end = max(start, min(totalSamples, Int(segment.end)))
            guard end > start else { continue }
            if let last = groups.last,
               end - last.0 <= maxCueSamples,
               start - last.1 <= maxGapSamples {
                groups[groups.count - 1].1 = end
            } else {
                groups.append((start, end))
            }
        }

        let padding = Int(
            Double(sampleRate) * Double(max(0, paddingMs)) / 1_000.0
        )
        var result: [Range<Int>] = []
        for group in groups {
            var start = max(0, group.0 - padding)
            let end = min(totalSamples, group.1 + padding)
            if let previous = result.last, start < previous.upperBound {
                start = previous.upperBound
            }
            guard start < end else { continue }
            result.append(start..<end)
        }
        return result
    }

    static func normalizedCueText(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func write(cues: [Cue], language: String?, format: String, to url: URL) throws {
        let content: String
        switch format.lowercased() {
        case "srt":
            content = srt(cues: cues)
        case "vtt":
            content = vtt(cues: cues)
        case "json":
            let entries: [[String: Any]] = cues.map { cue in
                [
                    "timestamps": [
                        "from": timestamp(cue.start, separator: ","),
                        "to": timestamp(cue.end, separator: ","),
                    ],
                    "text": cue.text,
                ]
            }
            let root: [String: Any] = [
                "language": language ?? "",
                "transcription": entries,
            ]
            let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
            return
        default:
            content = cues.map(\.text).joined(separator: "\n") + (cues.isEmpty ? "" : "\n")
        }
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func srt(cues: [Cue]) -> String {
        cues.enumerated().map { index, cue in
            "\(index + 1)\n\(timestamp(cue.start, separator: ",")) --> \(timestamp(cue.end, separator: ","))\n\(cue.text)\n"
        }.joined(separator: "\n") + (cues.isEmpty ? "" : "\n")
    }

    private static func vtt(cues: [Cue]) -> String {
        var output = "WEBVTT\n\n"
        for (index, cue) in cues.enumerated() {
            output += "\(index + 1)\n"
            output += "\(timestamp(cue.start, separator: ".")) --> \(timestamp(cue.end, separator: "."))\n"
            output += "\(cue.text)\n\n"
        }
        return output
    }

    private static func timestamp(_ seconds: Double, separator: String) -> String {
        let totalMs = max(0, Int((seconds * 1000).rounded()))
        let hours = totalMs / 3_600_000
        let minutes = (totalMs % 3_600_000) / 60_000
        let secs = (totalMs % 60_000) / 1000
        let ms = totalMs % 1000
        return String(format: "%02d:%02d:%02d%@%03d", hours, minutes, secs, separator, ms)
    }
}

/// Reads the 16 kHz mono signed-16-bit WAV produced by TranscriptionService's
/// audio preparation step into the float32 PCM expected by transcribe.cpp.
enum WAVPCM16Reader {
    enum ReadError: LocalizedError {
        case invalidHeader
        case unsupportedFormat
        case missingData

        var errorDescription: String? {
            switch self {
            case .invalidHeader: return L.tr("qwen.error.invalid_wav")
            case .unsupportedFormat: return L.tr("qwen.error.unsupported_wav")
            case .missingData: return L.tr("qwen.error.missing_audio_data")
            }
        }
    }

    static func load(url: URL) throws -> [Float] {
        let data = try Data(contentsOf: url)
        guard data.count >= 12,
              String(data: data[0..<4], encoding: .ascii) == "RIFF",
              String(data: data[8..<12], encoding: .ascii) == "WAVE"
        else { throw ReadError.invalidHeader }

        var offset = 12
        var formatTag: UInt16 = 0
        var channels: UInt16 = 0
        var rate: UInt32 = 0
        var bits: UInt16 = 0
        var dataRange: Range<Int>?
        while offset + 8 <= data.count {
            let id = String(data: data[offset..<offset + 4], encoding: .ascii) ?? ""
            let size = Int(readUInt32(data, at: offset + 4))
            let bodyStart = offset + 8
            guard bodyStart + size <= data.count else { break }
            if id == "fmt " {
                guard size >= 16 else { throw ReadError.invalidHeader }
                formatTag = readUInt16(data, at: bodyStart)
                channels = readUInt16(data, at: bodyStart + 2)
                rate = readUInt32(data, at: bodyStart + 4)
                bits = readUInt16(data, at: bodyStart + 14)
            } else if id == "data" {
                dataRange = bodyStart..<(bodyStart + size)
                break
            }
            offset = bodyStart + size + (size % 2)
        }
        guard formatTag == 1, channels == 1, rate == 16_000, bits == 16 else {
            throw ReadError.unsupportedFormat
        }
        guard let dataRange else { throw ReadError.missingData }

        let count = dataRange.count / 2
        var samples = [Float](repeating: 0, count: count)
        data.withUnsafeBytes { raw in
            for index in 0..<count {
                let value = raw.loadUnaligned(
                    fromByteOffset: dataRange.lowerBound + index * 2,
                    as: Int16.self
                )
                samples[index] = Float(Int16(littleEndian: value)) / 32768.0
            }
        }
        return samples
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
