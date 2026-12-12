import Combine
import Foundation
import Testing
import TransCore
@testable import Trans2

/// Drives the real AppModel pipeline (queue → whisper → translation → result)
/// without the UI. Opt in with `TRANS2_E2E=1`; needs the local mock server on
/// 127.0.0.1:8765 and a whisper model on disk.
@Suite(.serialized)
@MainActor
struct AppModelPipelineTests {
    nonisolated private static var runsSubtitleTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["TRANS2_SRT_E2E"] == "1" || environment["TRANS2_E2E"] == "1"
    }

    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["TRANS2_E2E"] == "1"))
    func queueRunsTranscriptionThenTranslationAndPublishesPreview() async throws {
        let whisperCLI = environment["TRANS2_E2E_WHISPER"]
            ?? "\(NSHomeDirectory())/Library/Application Support/WhisperMac/custom-runtime/bin/whisper-cli"
        let modelPath = environment["TRANS2_E2E_MODEL"]
            ?? "\(NSHomeDirectory())/Library/Application Support/WhisperMac/runtime/Models/ggml-large-v3-turbo.bin"
        let apiBase = environment["TRANS2_E2E_API"] ?? "http://127.0.0.1:8765/v1"

        let root = FileManager.default.temporaryDirectory
            .appending(path: "trans2-appmodel-\(UUID().uuidString)", directoryHint: .isDirectory)
        let support = root.appending(path: "support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "trans2-e2e-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var translation = TranslationSettings()
        translation.isEnabled = true
        translation.backend = .api
        translation.targetLanguage = .zh
        translation.polish = false
        translation.outputMode = .bilingual
        defaults.set(whisperCLI, forKey: "whisperCLIPath")
        defaults.set(modelPath, forKey: "modelPath")
        defaults.set(root.path, forKey: "outputDirectoryPath")
        defaults.set(["srt"], forKey: "outputFormats")
        defaults.set(try JSONEncoder().encode(translation), forKey: "translationSettings")

        let secrets = MemorySecretStore()
        let store = ProviderStore(secrets: secrets)
        _ = try store.upsert(
            Provider(
                id: "mock",
                name: "Mock",
                baseURL: apiBase,
                model: "mock",
                apiKey: "test-key",
                requiresKey: true
            ),
            activate: true
        )
        try store.save(to: support.appending(path: "providers.json"))

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults,
            providerStore: store,
            supportDirectory: support
        )
        #expect(model.activeProviderID == "mock")
        #expect(model.translationModelName == "mock")
        #expect(model.canStart == false) // empty queue

        let audio = root.appending(path: "speech.wav")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-o", audio.path, "--data-format=LEI16@16000", "Hello world. This is a test of the transcription and translation pipeline."]
        try say.run()
        say.waitUntilExit()
        #expect(say.terminationStatus == 0)

        model.addMediaURLs([audio])
        await model.waitForMediaScan()
        #expect(model.inputFiles.count == 1)
        #expect(model.canStart)

        model.startTranscription()
        for _ in 0..<240 {
            if !model.isRunning, model.lastOutcome != nil { break }
            try await Task.sleep(for: .seconds(1))
        }

        guard case let .succeeded(_, outputs)? = model.lastOutcome else {
            Issue.record("run did not succeed: \(String(describing: model.lastOutcome)); logs=\(model.logsText)")
            return
        }
        let translated = try #require(outputs.first { $0.lastPathComponent.hasSuffix(".zh.srt") })
        let text = try String(contentsOf: translated, encoding: .utf8)
        #expect(text.contains("你好"))
        #expect(text.lowercased().contains("hello"))
        #expect(model.previewFiles.contains { $0.url == translated })
        #expect(model.lastTranslationCount >= 1)
        #expect(model.lastTranslationFailureCount == 0)
    }
}

extension AppModelPipelineTests {
    @Test(.enabled(if: Self.runsSubtitleTests))
    func subtitleOnlyQueueSkipsWhisperAndWritesToOutputDirectory() async throws {
        let apiBase = ProcessInfo.processInfo.environment["TRANS2_E2E_API"] ?? "http://127.0.0.1:8765/v1"
        let root = FileManager.default.temporaryDirectory
            .appending(path: "trans2-srt-\(UUID().uuidString)", directoryHint: .isDirectory)
        let support = root.appending(path: "support", directoryHint: .isDirectory)
        let output = root.appending(path: "out", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "trans2-srt-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var translation = TranslationSettings()
        translation.isEnabled = true
        translation.backend = .api
        translation.targetLanguage = .zh
        translation.polish = false
        translation.outputMode = .bilingual
        defaults.set(output.path, forKey: "outputDirectoryPath")
        defaults.set(try JSONEncoder().encode(translation), forKey: "translationSettings")

        let store = ProviderStore(secrets: MemorySecretStore())
        _ = try store.upsert(
            Provider(id: "mock", name: "Mock", baseURL: apiBase, model: "mock", apiKey: "k"),
            activate: true
        )
        try store.save(to: support.appending(path: "providers.json"))

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults,
            providerStore: store,
            supportDirectory: support
        )

        let source = root.appending(path: "existing.srt")
        try """
        1
        00:00:01,000 --> 00:00:02,000
        Existing subtitle

        """.write(to: source, atomically: true, encoding: .utf8)

        let otherDirectory = root.appending(path: "other")
        try FileManager.default.createDirectory(at: otherDirectory, withIntermediateDirectories: true)
        let sameName = otherDirectory.appending(path: "existing.srt")
        try subtitle("Second subtitle").write(to: sameName, atomically: true, encoding: .utf8)
        let existingOutput = output.appending(path: "existing.zh.srt")
        let previousContents = "Keep this existing output"
        try previousContents.write(to: existingOutput, atomically: true, encoding: .utf8)

        model.addMediaURLs([source, sameName])
        await model.waitForMediaScan()
        #expect(model.inputFiles.count == 2)
        #expect(model.canStart)
        let predicted = model.expectedOutputFiles
        #expect(predicted.map(\.lastPathComponent) == ["existing.zh-1.srt", "existing.zh-2.srt"])

        model.startTranscription()
        await model.waitForTranscription()
        #expect(model.lastOutcome == .succeeded(inputFileCount: 2, outputFiles: predicted))
        #expect(model.lastRunOutputFiles == predicted)

        let first = try #require(predicted.first)
        let second = try #require(predicted.last)
        #expect(try String(contentsOf: existingOutput, encoding: .utf8) == previousContents)
        #expect(try String(contentsOf: first, encoding: .utf8).contains("译：Existing subtitle"))
        #expect(try String(contentsOf: second, encoding: .utf8).contains("译：Second subtitle"))
        #expect(model.queueState(for: source) == .done)
        #expect(model.queueState(for: sameName) == .done)
    }
}

extension AppModelPipelineTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TRANS2_E2E"] == "1"))
    func duringTranscriptionPipelineTranslatesEachFileAsItFinishes() async throws {
        let whisperCLI = ProcessInfo.processInfo.environment["TRANS2_E2E_WHISPER"]
            ?? "\(NSHomeDirectory())/Library/Application Support/WhisperMac/custom-runtime/bin/whisper-cli"
        let modelPath = ProcessInfo.processInfo.environment["TRANS2_E2E_MODEL"]
            ?? "\(NSHomeDirectory())/Library/Application Support/WhisperMac/runtime/Models/ggml-large-v3-turbo.bin"
        let apiBase = ProcessInfo.processInfo.environment["TRANS2_E2E_API"] ?? "http://127.0.0.1:8765/v1"

        let root = FileManager.default.temporaryDirectory
            .appending(path: "trans2-pipeline-\(UUID().uuidString)", directoryHint: .isDirectory)
        let support = root.appending(path: "support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "trans2-pipeline-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var translation = TranslationSettings()
        translation.isEnabled = true
        translation.backend = .api
        translation.targetLanguage = .zh
        translation.polish = false
        translation.timing = .duringTranscription
        defaults.set(whisperCLI, forKey: "whisperCLIPath")
        defaults.set(modelPath, forKey: "modelPath")
        defaults.set(root.path, forKey: "outputDirectoryPath")
        defaults.set(["srt"], forKey: "outputFormats")
        defaults.set(try JSONEncoder().encode(translation), forKey: "translationSettings")

        let store = ProviderStore(secrets: MemorySecretStore())
        _ = try store.upsert(
            Provider(id: "mock", name: "Mock", baseURL: apiBase, model: "mock", apiKey: "k"),
            activate: true
        )
        try store.save(to: support.appending(path: "providers.json"))

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults,
            providerStore: store,
            supportDirectory: support
        )

        var audioFiles: [URL] = []
        for index in 0..<2 {
            let audio = root.appending(path: "speech-\(index).wav")
            let say = Process()
            say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            say.arguments = [
                "-v", "Samantha",
                "-o", audio.path,
                "--data-format=LEI16@16000",
                "Hello world number \(index + 1). This is a pipeline test.",
            ]
            try say.run()
            say.waitUntilExit()
            #expect(say.terminationStatus == 0)
            audioFiles.append(audio)
        }

        model.addMediaURLs(audioFiles)
        await model.waitForMediaScan()
        #expect(model.inputFiles.count == 2)
        #expect(model.canStart)

        model.startTranscription()
        for _ in 0..<240 {
            if !model.isRunning, model.lastOutcome != nil { break }
            try await Task.sleep(for: .seconds(1))
        }

        guard case let .succeeded(_, outputs)? = model.lastOutcome else {
            Issue.record("pipeline run failed: \(String(describing: model.lastOutcome)); \(model.logsText)")
            return
        }
        let translated = outputs.filter { $0.lastPathComponent.hasSuffix(".zh.srt") }
        #expect(translated.count == 2)
        #expect(model.pipelinedTranslatedFiles == 2)
        #expect(model.lastTranslationFailureCount == 0)
    }
}

extension AppModelPipelineTests {
    @Test(.enabled(if: Self.runsSubtitleTests))
    func customSuffixIsUsedForTranslatedFiles() async throws {
        let apiBase = ProcessInfo.processInfo.environment["TRANS2_E2E_API"] ?? "http://127.0.0.1:8765/v1"
        let root = FileManager.default.temporaryDirectory
            .appending(path: "trans2-suffix-e2e-\(UUID().uuidString)", directoryHint: .isDirectory)
        let support = root.appending(path: "support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "trans2-suffix-e2e-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var translation = TranslationSettings()
        translation.isEnabled = true
        translation.backend = .api
        translation.targetLanguage = .zh
        translation.polish = false
        translation.outputMode = .bilingual
        translation.suffix = "_{lang}_sub"
        defaults.set(try JSONEncoder().encode(translation), forKey: "translationSettings")

        let store = ProviderStore(secrets: MemorySecretStore())
        _ = try store.upsert(
            Provider(id: "mock", name: "Mock", baseURL: apiBase, model: "mock", apiKey: "k"),
            activate: true
        )
        try store.save(to: support.appending(path: "providers.json"))

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults,
            providerStore: store,
            supportDirectory: support
        )

        let source = root.appending(path: "clip.srt")
        try """
        1
        00:00:01,000 --> 00:00:02,000
        Custom suffix check

        """.write(to: source, atomically: true, encoding: .utf8)

        model.addMediaURLs([source])
        await model.waitForMediaScan()
        #expect(model.canStart)

        model.startTranscription()
        for _ in 0..<120 {
            if !model.isRunning, model.lastOutcome != nil { break }
            try await Task.sleep(for: .milliseconds(200))
        }

        guard case .succeeded = model.lastOutcome else {
            Issue.record("run failed: \(String(describing: model.lastOutcome)); \(model.logsText)")
            return
        }
        let translated = root.appending(path: "clip_zh_sub.srt")
        #expect(FileManager.default.fileExists(atPath: translated.path))
        #expect(model.lastRunOutputFiles.contains(translated))

        // Progress bookkeeping the status card reads.
        #expect(model.translatedFileCount == 1)
        #expect(model.runFileResults[source]?.translation?.outputURL == translated)
        #expect(model.runStartedAt == nil)
        #expect((model.lastRunDuration ?? 0) > 0)
        #expect(model.queueState(for: source) == .done)
        #expect(model.activeCueProgress == nil)
    }
}


extension AppModelPipelineTests {
    @Test(.enabled(if: Self.runsSubtitleTests), arguments: TranslationTiming.allCases)
    func mixedQueueTracksSameNameInputsIndividually(timing: TranslationTiming) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "trans2-mixed-\(UUID().uuidString)")
        let support = root.appending(path: "support")
        let badDirectory = root.appending(path: "bad")
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: badDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suite = "trans2-mixed-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ProviderStore(secrets: MemorySecretStore())
        _ = try store.upsert(Provider(
            id: "mock", name: "Mock",
            baseURL: environment["TRANS2_E2E_API"] ?? "http://127.0.0.1:8765/v1",
            model: "mock", apiKey: "k"
        ), activate: true)
        try store.save(to: support.appending(path: "providers.json"))

        let script = root.appending(path: "fake-whisper")
        try """
        #!/bin/sh
        while [ "$#" -gt 0 ]; do
          if [ "$1" = "-of" ]; then
            shift
            printf '1\\n00:00:00,000 --> 00:00:01,000\\nFake transcript\\n' > "$1.srt"
          fi
          shift
        done
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let fakeModel = root.appending(path: "fake-model.bin")
        try Data([1]).write(to: fakeModel)

        let srt = root.appending(path: "clip.srt")
        let original = subtitle("Original subtitle")
        try original.write(to: srt, atomically: true, encoding: .utf8)
        let audio = root.appending(path: "clip.wav")
        let silence = Data(count: 3_200)
        try (AudioExtractor.wavHeader(dataByteCount: silence.count) + silence).write(to: audio)
        let badAudio = badDirectory.appending(path: "clip.wav")
        try Data([1]).write(to: badAudio)

        var settings = TranslationSettings()
        settings.isEnabled = true
        settings.polish = false
        settings.apiRetries = 0
        settings.timing = timing
        defaults.set(script.path, forKey: "whisperCLIPath")
        defaults.set(fakeModel.path, forKey: "modelPath")
        defaults.set(root.path, forKey: "outputDirectoryPath")
        defaults.set(["srt"], forKey: "outputFormats")
        defaults.set(try JSONEncoder().encode(settings), forKey: "translationSettings")

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults, providerStore: store, supportDirectory: support
        )
        model.addMediaURLs([srt, badAudio, audio])
        await model.waitForMediaScan()
        var fileChanges: [URL] = []
        let observer = model.$currentInputID.compactMap { $0 }.sink { fileChanges.append($0) }
        defer { observer.cancel() }

        #expect(model.expectedOutputFiles.contains { $0.lastPathComponent == "clip-2.srt" })
        #expect(model.canStart)
        model.startTranscription()
        await model.waitForTranscription()

        #expect(fileChanges.first == badAudio)
        #expect(fileChanges.contains(audio))
        #expect(model.queueState(for: srt) == .done)
        #expect(model.queueState(for: audio) == .done)
        #expect(model.queueState(for: badAudio) == .failed)
        #expect(model.runFileResults[badAudio]?.failure != nil)
        #expect(model.runFileResults[audio]?.translation?.outputURL.lastPathComponent == "clip-2.zh.srt")
        #expect(try String(contentsOf: srt, encoding: .utf8) == original)
        #expect(model.lastOutcome == .partiallySucceeded(
            successCount: 2, failureCount: 1, outputFiles: model.lastRunOutputFiles
        ))
        #expect(model.lastRunOutputFiles.count == 3)
    }

    private func subtitle(_ text: String) -> String {
        "1\n00:00:01,000 --> 00:00:02,000\n\(text)\n"
    }
}
