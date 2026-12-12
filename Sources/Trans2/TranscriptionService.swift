import Foundation

struct BatchTranscriptionInput: Sendable {
    let inputURL: URL
    let outputDirectory: URL
    var outputPrefix: URL? = nil
}

struct TranscriptionService {
    private let audioPreprocessorPath = "/usr/bin/afconvert"

    func transcribeBatch(
        inputs: [BatchTranscriptionInput],
        whisperCLIPath: String,
        modelPath: String,
        formats: Set<OutputFormat>,
        sourceLanguage: String,
        translatesToEnglish: Bool,
        usesTextContext: Bool = false,
        vadSettings: VADSettings = .default,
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
        await onLog(L.tr("transcription.start_audio_prep"))
        let fileManager = FileManager.default
        let outputPrefixes = await Self.uniqueOutputPrefixes(for: inputs, formats: formats) { name in
            await onLog(L.tr("log.output_renamed", name))
        }
        var temporaryPaths: [URL] = []
        defer {
            for url in temporaryPaths {
                try? fileManager.removeItem(at: url)
            }
        }

        var reports = Array<TranscriptionReport?>(repeating: nil, count: inputs.count)
        var prepared: [(index: Int, wav: URL, stagedPrefix: URL, audioCommand: String)] = []
        let audioPreparationStartedAt = Date()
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
                let fileStartedAt = Date()
                let command = try await prepareAudio(
                    input: input.inputURL,
                    wavURL: wav,
                    runLog: runLog,
                    onProgress: { fraction in await onInputAudioProgress?(index, fraction) },
                    onLog: onLog
                )
                prepared.append((
                    index, wav, directory.appending(path: outputPrefixes[index].lastPathComponent), command
                ))
                await onLog(L.tr(
                    "transcription.audio_prep_file_finished",
                    input.inputURL.lastPathComponent,
                    Date().timeIntervalSince(fileStartedAt)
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
        await onLog(L.tr("transcription.audio_prep_finished", Date().timeIntervalSince(audioPreparationStartedAt)))

        guard !prepared.isEmpty else { return reports.compactMap { $0 } }
        let whisperArguments = WhisperInvocation.arguments(
            modelPath: modelPath,
            wavPaths: prepared.map(\.wav.path),
            outputPrefixes: prepared.map(\.stagedPrefix.path),
            formats: formats,
            sourceLanguage: sourceLanguage,
            translatesToEnglish: translatesToEnglish,
            usesTextContext: usesTextContext,
            vadSettings: vadSettings
        )

        await onStageChange(.transcribing)
        await onLog(L.tr("transcription.start_whisper"))
        let whisperStartedAt = Date()
        var whisperCommand = ""
        var whisperFailure: String?
        do {
            whisperCommand = try await TranscriptionRunLog.run(
                executable: whisperCLIPath,
                arguments: whisperArguments,
                log: runLog,
                onOutput: { stream, line in
                    if stream == .stdout, let segment = LiveSegmentParser.parse(line) {
                        await onSegment?(segment)
                    }
                    guard let filtered = CommandLogFilter.filteredLine(for: stream, tool: .whisper, line: line) else {
                        return
                    }
                    await onLog("[whisper \(stream.label)] \(filtered)")
                    if let progress = parseWhisperProgress(from: line) {
                        await onTranscriptionProgress(progress)
                    }
                }
            ).command
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            whisperFailure = error.localizedDescription
        }
        await onLog(L.tr("transcription.whisper_finished", Date().timeIntervalSince(whisperStartedAt)))

        try Task.checkCancellation()
        for entry in prepared {
            var published: [URL] = []
            var failure: String?
            for output in OutputPaths.outputFiles(prefix: outputPrefixes[entry.index], formats: formats) {
                let stagedFile = entry.stagedPrefix.appendingPathExtension(output.pathExtension)
                guard OutputPaths.exists(stagedFile) else {
                    failure = failure ?? whisperFailure ?? L.tr("transcription.missing_output", output.lastPathComponent)
                    continue
                }
                do {
                    try OutputPaths.publish(stagedFile, to: output)
                    published.append(output)
                } catch {
                    failure = failure ?? error.localizedDescription
                }
            }
            reports[entry.index] = TranscriptionReport(
                audioPreparationCommand: entry.audioCommand,
                whisperCommand: whisperCommand,
                outputFiles: published,
                failure: failure
            )
            if let failure { await onInputFailure?(entry.index, failure) }
        }
        await onStageChange(.finished)
        await onLog(L.tr("transcription.batch_total_time", Date().timeIntervalSince(startedAt)))
        return reports.compactMap { $0 }
    }

    static func uniqueOutputPrefixes(
        for inputs: [BatchTranscriptionInput],
        formats: Set<OutputFormat>,
        onBump: @escaping @Sendable (String) async -> Void
    ) async -> [URL] {
        var takenPrefixes: Set<String> = []
        var prefixes: [URL] = []
        prefixes.reserveCapacity(inputs.count)
        for input in inputs {
            let basePrefix = OutputPaths.outputPrefixURL(for: input.inputURL, outputDirectory: input.outputDirectory)
            let prefix = input.outputPrefix ?? OutputPaths.uniqueOutputPrefix(
                for: input.inputURL,
                outputDirectory: input.outputDirectory,
                formats: formats,
                takenPrefixes: takenPrefixes
            )
            if prefix.lastPathComponent != basePrefix.lastPathComponent {
                await onBump(prefix.lastPathComponent)
            }
            takenPrefixes.insert(prefix.path)
            prefixes.append(prefix)
        }
        return prefixes
    }

    /// AVFoundation handles container edits that cannot be represented by one AAC segment.
    func prepareAudio(
        input: URL,
        wavURL: URL,
        runLog: TranscriptionRunLog? = nil,
        onProgress: @escaping @Sendable (Double) async -> Void = { _ in },
        onLog: @escaping @Sendable (String) async -> Void = { _ in }
    ) async throws -> String {
        let isNetworkVolume = (try? input.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == false
        if isNetworkVolume {
            await onLog(L.tr("transcription.network_volume", input.deletingLastPathComponent().path))
        }

        // ISO base media files can skip most of the video bytes when the audio
        // is muxed in coarse runs; fall through to AVFoundation otherwise.
        do {
            if let description = try await extractWithISODemuxer(
                input: input,
                wavURL: wavURL,
                runLog: runLog,
                onProgress: onProgress,
                onLog: onLog
            ) {
                return description
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            await onLog(L.tr("transcription.demux_fallback", error.localizedDescription))
        }

        do {
            try await AudioExtractor().extract(input: input, output: wavURL, onProgress: onProgress)
            let description = "AVFoundation extract \(input.path) -> \(wavURL.path)"
            await runLog?.append("\(Date().ISO8601Format()) command: \(description)")
            return description
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // This fallback strips ISO container edits. Use it only with
            // standalone formats that do not carry a movie timeline.
            let standaloneExtensions: Set<String> = ["wav", "mp3", "aac", "flac", "aiff", "aif"]
            guard standaloneExtensions.contains(input.pathExtension.lowercased()) else { throw error }
            if case AudioExtractionError.recordingTooLong = error { throw error }
            await onLog(L.tr("transcription.av_fallback", error.localizedDescription))
        }

        let arguments = [
            "-f", "WAVE",
            "-d", "LEI16@16000",
            "-c", "1",
            input.path,
            wavURL.path,
        ]
        let result = try await TranscriptionRunLog.run(
            executable: audioPreprocessorPath,
            arguments: arguments,
            log: runLog,
            onOutput: { stream, line in
                guard let filtered = CommandLogFilter.filteredLine(for: stream, tool: .audioPreprocessor, line: line) else {
                    return
                }
                await onLog("[afconvert \(stream.label)] \(filtered)")
            }
        )
        await onProgress(1)
        return result.command
    }

    /// Returns nil when the file is not a supported ISO container, so the
    /// caller can fall back without treating it as an error.
    private func extractWithISODemuxer(
        input: URL,
        wavURL: URL,
        runLog: TranscriptionRunLog?,
        onProgress: @escaping @Sendable (Double) async -> Void,
        onLog: @escaping @Sendable (String) async -> Void
    ) async throws -> String? {
        let isoExtensions: Set<String> = ["mp4", "m4v", "mov", "m4a"]
        guard isoExtensions.contains(input.pathExtension.lowercased()) else { return nil }
        guard let timeline = try await AudioExtractor.singleSegmentTimeline(for: input) else { return nil }

        let track: ISOAudioTrack
        do {
            track = try ISOAudioDemuxer.readTrack(from: input)
            _ = try track.adtsParameters()
        } catch ISOAudioError.unsupportedCodec(let codec) {
            await onLog(L.tr("transcription.demux_unsupported", codec))
            return nil
        }
        guard track.hasConstantPacketTiming else { return nil }

        let fileSize = Int64((try? FileManager.default.attributesOfItem(atPath: input.path)[.size] as? Int) ?? 0)
        let plan = ISOAudioDemuxer.plan(for: track, fileSize: fileSize)
        let aacURL = FileManager.default.temporaryDirectory
            .appending(path: "trans2-audio-\(UUID().uuidString).aac")
        let decodedURL = aacURL.deletingPathExtension().appendingPathExtension("wav")
        defer {
            try? FileManager.default.removeItem(at: aacURL)
            try? FileManager.default.removeItem(at: decodedURL)
        }

        await onLog(L.tr(
            "transcription.demux_plan",
            planName(plan),
            track.totalAudioBytes / 1024,
            fileSize / 1024
        ))

        let startedAt = Date()
        let result = try await ISOAudioDemuxer.extract(
            track: track,
            from: input,
            to: aacURL,
            plan: plan,
            onProgress: { fraction in await onProgress(fraction * 0.9) }
        )
        guard result.frames == track.totalSamples else {
            throw ISOAudioError.decodeFailed(L.tr("audio.error.incomplete"))
        }
        await onLog(L.tr(
            "transcription.demux_extracted",
            result.plan,
            result.bytesRead / 1024,
            result.frames,
            Date().timeIntervalSince(startedAt)
        ))

        _ = try await TranscriptionRunLog.run(
            executable: audioPreprocessorPath,
            arguments: ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aacURL.path, decodedURL.path],
            log: runLog,
            onOutput: { stream, line in
                guard let filtered = CommandLogFilter.filteredLine(
                    for: stream,
                    tool: .audioPreprocessor,
                    line: line
                ) else { return }
                await onLog("[afconvert \(stream.label)] \(filtered)")
            }
        )
        try await AudioExtractor().extract(input: decodedURL, output: wavURL, timeline: timeline) { fraction in
            await onProgress(0.9 + 0.1 * fraction)
        }
        return "ISO demux (\(result.plan)) \(input.path) -> \(wavURL.path)"
    }

    private func planName(_ plan: ISOAudioDemuxer.Plan) -> String {
        switch plan {
        case let .selective(ranges, _): return "selective(\(ranges.count) reads)"
        case .sequential: return "sequential"
        }
    }

    private func parseWhisperProgress(from line: String) -> Double? {
        guard let range = line.range(of: #"progress =\s*([0-9]{1,3})%"#, options: .regularExpression) else {
            return nil
        }

        let match = String(line[range])
        let percentText = match
            .replacingOccurrences(of: "progress =", with: "")
            .replacingOccurrences(of: "%", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let percent = Double(percentText) else {
            return nil
        }

        return min(max(percent / 100.0, 0), 1)
    }
}
