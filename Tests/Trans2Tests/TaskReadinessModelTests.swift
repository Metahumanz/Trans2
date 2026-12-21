import Foundation
import Testing
import TransCore
@testable import Trans2

@MainActor
struct TaskReadinessModelTests {
    @Test
    func missingAPIKeyIsAStartBlockerAndSavingOneClearsIt() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "trans2-readiness-\(UUID().uuidString)", directoryHint: .isDirectory)
        let support = root.appending(path: "support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "trans2-readiness-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "autoCheckUpdates")

        var translation = TranslationSettings()
        translation.isEnabled = true
        translation.backend = .api
        defaults.set(try JSONEncoder().encode(translation), forKey: "translationSettings")
        defaults.set(["txt"], forKey: "outputFormats")

        let store = ProviderStore(secrets: MemorySecretStore())
        let provider = Provider(
            id: "provider-without-key",
            name: "Missing Key",
            baseURL: "https://api.example.com/v1",
            model: "example-model",
            apiKey: "",
            requiresKey: true
        )
        _ = try store.upsert(provider, activate: true)
        try store.save(to: support.appending(path: "providers.json"))

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults,
            providerStore: store,
            supportDirectory: support,
            mediaURLExpander: { $0 }
        )
        model.inputFiles = [URL(fileURLWithPath: "/tmp/interview.wav")]

        #expect(!model.activeProviderHasKey)
        #expect(model.startDisabledReason == .missingTranslationKey)
        // Enabling translation makes the required SRT visible in the format
        // selection instead of letting the UI show it as off.
        #expect(model.outputFormats.contains(.srt))

        let saved = model.saveProvider(
            Provider(
                id: provider.id,
                name: provider.name,
                baseURL: provider.baseURL,
                model: provider.model,
                apiKey: "test-key",
                requiresKey: true
            ),
            activate: true
        )
        #expect(saved != nil)
        #expect(model.activeProviderHasKey)
        #expect(model.startDisabledReason != .missingTranslationKey)
    }

    @Test
    func enablingTranslationAddsSRTToTheSelectedFormats() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "trans2-formats-\(UUID().uuidString)", directoryHint: .isDirectory)
        let support = root.appending(path: "support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "trans2-formats-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "autoCheckUpdates")
        defaults.set(["txt"], forKey: "outputFormats")
        defaults.set(try JSONEncoder().encode(TranslationSettings()), forKey: "translationSettings")

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults,
            providerStore: ProviderStore(secrets: MemorySecretStore()),
            supportDirectory: support,
            mediaURLExpander: { $0 }
        )
        #expect(!model.outputFormats.contains(.srt))

        model.translationSettings.isEnabled = true
        #expect(model.outputFormats.contains(.srt))

        model.setFormat(.srt, enabled: false)
        #expect(model.outputFormats.contains(.srt))
    }

    @Test
    func mediaAdditionFeedbackClearsAfterItsDisplayDuration() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "trans2-feedback-\(UUID().uuidString)", directoryHint: .isDirectory)
        let support = root.appending(path: "support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "trans2-feedback-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "autoCheckUpdates")
        defaults.set(try JSONEncoder().encode(TranslationSettings()), forKey: "translationSettings")

        let model = AppModel(
            completionNotifier: CompletionNotifier(isEligibleForNotifications: { false }),
            defaults: defaults,
            providerStore: ProviderStore(secrets: MemorySecretStore()),
            supportDirectory: support,
            mediaURLExpander: { $0 }
        )
        model.mediaFeedbackDisplayDuration = .milliseconds(50)
        model.addMediaURLs([URL(fileURLWithPath: "/tmp/trans2-feedback.wav")])
        await model.waitForMediaScan()
        #expect(!model.mediaAdditionFeedback.isEmpty)

        try await Task.sleep(for: .milliseconds(250))
        #expect(model.mediaAdditionFeedback.isEmpty)
    }
}
