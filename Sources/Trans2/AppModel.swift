import AppKit
import Combine
import Foundation
import TransCore
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    @Published var inputFiles: [URL]
    @Published var appLanguage: AppLanguage {
        didSet {
            L.setAppLanguage(appLanguage)
            refreshLocalizedContent()
        }
    }
    @Published var outputDirectoryPath: String {
        didSet { store(outputDirectoryPath, forKey: Keys.outputDirectoryPath) }
    }
    @Published var whisperCLIPath: String {
        didSet {
            store(whisperCLIPath, forKey: Keys.whisperCLIPath)
            refreshVADCLICapability()
        }
    }
    @Published var modelPath: String {
        didSet { store(modelPath, forKey: Keys.modelPath) }
    }
    @Published var accelerationMode: AccelerationMode {
        didSet { store(accelerationMode.rawValue, forKey: Keys.accelerationMode) }
    }
    @Published var outputFormats: Set<OutputFormat> {
        didSet { store(Array(outputFormats).map(\.rawValue).sorted(), forKey: Keys.outputFormats) }
    }
    @Published var sourceLanguage: String {
        didSet { store(sourceLanguage, forKey: Keys.sourceLanguage) }
    }
    @Published var translatesToEnglish: Bool {
        didSet { store(translatesToEnglish, forKey: Keys.translatesToEnglish) }
    }
    @Published var usesTextContext: Bool {
        didSet { store(usesTextContext, forKey: Keys.usesTextContext) }
    }
    @Published var advancedOptionsDisplayMode: AdvancedOptionsDisplayMode {
        didSet { store(advancedOptionsDisplayMode.rawValue, forKey: Keys.advancedOptionsDisplayMode) }
    }
    @Published private(set) var availableTranscriptionModels: [TranscriptionModelOption] = []
    @Published private(set) var selectedTranscriptionModelID = ""
    @Published private(set) var transcriptionModelScanMessage = ""
    @Published private(set) var isDownloadingQwenModel = false
    @Published private(set) var qwenModelDownloadedBytes: Int64 = 0
    @Published private(set) var qwenModelDownloadTotalBytes: Int64?
    @Published private(set) var qwenModelDownloadStatus = ""
    @Published var vadSettings: VADSettings {
        didSet {
            if let data = try? JSONEncoder().encode(vadSettings) {
                defaults.set(data, forKey: Keys.vadSettings)
            }
            if vadSettings.isEnabled { refreshVADCLICapability() }
        }
    }
    @Published var huggingFaceDownloadSource: HuggingFaceDownloadSource {
        didSet { store(huggingFaceDownloadSource.rawValue, forKey: Keys.huggingFaceDownloadSource) }
    }
    @Published var customHuggingFaceEndpoint: String {
        didSet {
            if HuggingFaceEndpoint.sanitizedBaseURL(from: customHuggingFaceEndpoint) != nil {
                defaults.set(customHuggingFaceEndpoint, forKey: Keys.customHuggingFaceEndpoint)
            }
        }
    }
    /// Translation half of the pipeline. Stored as one JSON blob so future
    /// fields decode with defaults instead of invalidating the whole setting.
    @Published var translationSettings: TranslationSettings {
        didSet {
            if let data = try? JSONEncoder().encode(translationSettings) {
                defaults.set(data, forKey: Keys.translationSettings)
            }
            let wasEnabled = oldValue.isEnabled
            let isEnabled = translationSettings.isEnabled
            if !wasEnabled, isEnabled {
                // Remember whether SRT was auto-added so turning translation
                // off can restore the user's previous format selection.
                if outputFormats.contains(.srt) {
                    srtAutoAddedForTranslation = false
                } else {
                    outputFormats.insert(.srt)
                    srtAutoAddedForTranslation = true
                }
            } else if wasEnabled, !isEnabled {
                if srtAutoAddedForTranslation {
                    if outputFormats.count > 1 {
                        outputFormats.remove(.srt)
                    }
                    srtAutoAddedForTranslation = false
                }
            } else if isEnabled, !outputFormats.contains(.srt) {
                // Defensive path for restored settings that predate the
                // selection snapshot.
                outputFormats.insert(.srt)
                srtAutoAddedForTranslation = true
            }
            defaults.set(srtAutoAddedForTranslation, forKey: Keys.srtAutoAddedForTranslation)
        }
    }
    @Published var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates) }
    }
    @Published private(set) var updateInfo: UpdateInfo?
    @Published private(set) var isCheckingForUpdates = false
    @Published private(set) var isDownloadingUpdate = false
    @Published private(set) var updateStatusText = ""
    @Published private(set) var downloadedUpdate: URL?
    @Published private(set) var providers: [Provider] = []
    @Published private(set) var activeProviderID: String?
    @Published private(set) var activeProviderHasKey = false
    @Published private(set) var lastRunTranslationWasEnabled = false
    @Published private(set) var lastRunTranslationTarget: Language = .zh
    @Published private(set) var lastRunTaskKind: TaskPlanKind = .nothing
    @Published private(set) var lastRunTranscriptionEngine: TranscriptionEngine = .whisper
    /// Segment-level progress of the file currently being translated.
    @Published private(set) var activeCueProgress: CueProgress?
    /// Start of the running batch; views tick elapsed time from it.
    @Published private(set) var runStartedAt: Date?
    /// Wall-clock duration of the last finished batch.
    @Published private(set) var lastRunDuration: TimeInterval?
    @Published private(set) var runFileResults: [URL: RunFileResult] = [:]
    var lastTranslationCount: Int { runFileResults.values.reduce(0) { $0 + ($1.translation?.translatedCount ?? 0) } }
    var lastTranslationFailureCount: Int { runFileResults.values.reduce(0) { $0 + ($1.translation?.errorCount ?? 0) } }
    var translatedFileCount: Int { runFileResults.values.filter { $0.translation != nil }.count }
    var pipelinedTranslatedFiles: Int { translatedFileCount }
    @Published var logs: [String]
    @Published var isRunning = false
    @Published var isCancelling = false
    @Published var statusText = ""
    @Published var overallProgress = 0.0
    @Published var currentFileProgress = 0.0
    @Published private(set) var currentInputID: URL?
    var currentFileName: String { currentInputID?.lastPathComponent ?? "" }
    @Published var currentStageDescription = ""
    @Published var currentTranscriptionProgress = 0.0
    @Published var isDownloadingRuntime = false
    @Published private(set) var isScanningMedia = false
    @Published private(set) var mediaAdditionFeedback = ""
    @Published private(set) var mediaAdditionFeedbackIsWarning = false
    @Published private(set) var vadCLICapability: WhisperCLICapability = .unchecked
    @Published private(set) var isDownloadingVADModel = false
    @Published var isRuntimeDownloadPromptPresented = false
    @Published var downloadedBytes: Int64 = 0
    @Published var downloadTotalBytes: Int64?
    @Published private(set) var previewFiles: [TranscriptPreviewFile] = []
    @Published private(set) var selectedPreviewFileID: URL?
    @Published private(set) var previewSegments: [TranscriptSegment] = []
    @Published private(set) var isLoadingPreview = false
    @Published private(set) var liveSegments: [TranscriptSegment] = []
    @Published private(set) var historyEntries: [HistoryEntry] = []

    // P0.1 presentation state: terminal outcome and in-flight stage of the
    // batch, so results survive `isRunning` ending and the UI never has to
    // parse localized status text to learn where the run stands.
    @Published private(set) var activePhase: ActiveRunPhase?
    @Published private(set) var activeSnapshot: AppConfigurationSnapshot?
    @Published private(set) var runEffectiveMode: AccelerationMode?
    @Published private(set) var runCoreMLStatus: CoreMLRuntimeStatus = .notRequested
    @Published private(set) var lastOutcome: TaskOutcome?
    @Published private(set) var lastRunOutputFiles: [URL] = []
    @Published var selectedResultFileID: URL?

    private let defaults: UserDefaults
    private let providerStore: ProviderStore
    private let supportDirectory: URL
    private let vadModelSearchRoots: [URL]?
    private let huggingFaceEnvironment: [String: String]
    private var activeCueInputID: URL?
    private var hasPresentedInitialRuntimePrompt = false
    private var transcriptionTask: Task<Void, Never>?
    private var runtimeDownloadTask: Task<Void, Never>?
    private var vadDownloadTask: Task<Void, Never>?
    private var qwenModelDownloadTask: Task<Void, Never>?
    private var vadCLICheckTask: Task<Void, Never>?
    private var previewLoadGeneration = 0
    private var mediaScanTask: Task<Void, Never>?
    private var mediaFeedbackClearTask: Task<Void, Never>?
    var mediaFeedbackDisplayDuration: Duration = .seconds(3)
    private var srtAutoAddedForTranslation = false
    private lazy var historyStore = TranscriptionHistoryStore()
    private let completionNotifier: CompletionNotifier
    private let mediaURLExpander: @Sendable ([URL]) async -> [URL]
    private let vadModelInstaller: @Sendable (
        URL,
        (@Sendable (RuntimeInstallerEvent) async -> Void)?
    ) async throws -> String
    private var keepAwakeToken: KeepAwakeToken?

    init(
        completionNotifier: CompletionNotifier? = nil,
        defaults: UserDefaults = .standard,
        providerStore: ProviderStore? = nil,
        supportDirectory: URL = AppPaths.supportDirectory,
        vadModelSearchRoots: [URL]? = nil,
        huggingFaceEnvironment: [String: String]? = nil,
        mediaURLExpander: @escaping @Sendable ([URL]) async -> [URL] = { urls in
            await PanelHelper.expandedMediaURLs(from: urls)
        },
        vadModelInstaller: @escaping @Sendable (
            URL,
            (@Sendable (RuntimeInstallerEvent) async -> Void)?
        ) async throws -> String = { baseURL, onEvent in
            try await RuntimeInstaller.installVADModel(baseURL: baseURL, onEvent: onEvent)
        }
    ) {
        self.completionNotifier = completionNotifier ?? CompletionNotifier()
        self.defaults = defaults
        self.supportDirectory = supportDirectory
        self.providerStore = providerStore
            ?? ProviderStore(secrets: FileSecretStore(path: supportDirectory.appending(path: "secrets.json")))
        self.vadModelSearchRoots = vadModelSearchRoots
        self.huggingFaceEnvironment = huggingFaceEnvironment ?? ProcessInfo.processInfo.environment
        self.mediaURLExpander = mediaURLExpander
        self.vadModelInstaller = vadModelInstaller
        let guessed = PathResolver.guessDefaults()
        let storedWhisperCLIPath = defaults.string(forKey: Keys.whisperCLIPath) ?? ""
        let resolvedWhisperCLIPath = PathResolver.resolveWhisperCLIPath(storedWhisperCLIPath)
        let initialWhisperCLIPath = resolvedWhisperCLIPath.isEmpty
            ? (storedWhisperCLIPath.isEmpty ? guessed.whisperCLIPath : storedWhisperCLIPath)
            : resolvedWhisperCLIPath
        let storedModelPath = defaults.string(forKey: Keys.modelPath) ?? ""
        let resolvedModelPath = PathResolver.resolveModelPath(storedModelPath, whisperCLIPath: initialWhisperCLIPath)
        let initialModelPath = resolvedModelPath.isEmpty
            ? (storedModelPath.isEmpty ? guessed.modelPath : storedModelPath)
            : resolvedModelPath
        let storedFormats = defaults.array(forKey: Keys.outputFormats) as? [String]
        let storedTranslationSettings = defaults.data(forKey: Keys.translationSettings)
        let initialTranslationSettings = storedTranslationSettings
            .flatMap { try? JSONDecoder().decode(TranslationSettings.self, from: $0) }
            ?? TranslationSettings()
        let storedAccelerationMode = defaults.string(forKey: Keys.accelerationMode)
        var selectedFormats = Set((storedFormats ?? []).compactMap(OutputFormat.init(rawValue:)))
        if selectedFormats.isEmpty {
            selectedFormats = [.txt, .srt]
        }
        let storedSrtAutoAdded = defaults.bool(forKey: Keys.srtAutoAddedForTranslation)
        let initialSrtAutoAddedForTranslation: Bool
        if initialTranslationSettings.isEnabled {
            if selectedFormats.contains(.srt) {
                initialSrtAutoAddedForTranslation = storedSrtAutoAdded
            } else {
                selectedFormats.insert(.srt)
                initialSrtAutoAddedForTranslation = true
            }
        } else {
            initialSrtAutoAddedForTranslation = false
        }
        let storedSourceLanguage = defaults.string(forKey: Keys.sourceLanguage) ?? WhisperLanguage.autoCode
        let storedVADSettings = defaults.data(forKey: Keys.vadSettings)
            .flatMap { try? JSONDecoder().decode(VADSettings.self, from: $0) } ?? .default
        let storedHFSource = defaults.string(forKey: Keys.huggingFaceDownloadSource)
            .flatMap(HuggingFaceDownloadSource.init(rawValue:))
        let legacyHFEndpoint = defaults.string(forKey: HuggingFaceEndpoint.storedValueDefaultsKey)
        let initialHFSource: HuggingFaceDownloadSource = {
            if let storedHFSource { return storedHFSource }
            guard let legacyHFEndpoint else { return .official }
            guard let normalized = HuggingFaceEndpoint.sanitizedBaseURL(from: legacyHFEndpoint) else { return .custom }
            if normalized == HuggingFaceEndpoint.hfMirrorBaseURL { return .hfMirror }
            if normalized == HuggingFaceEndpoint.defaultBaseURL { return .official }
            return .custom
        }()
        let initialCustomHFEndpoint = defaults.string(forKey: Keys.customHuggingFaceEndpoint)
            ?? (initialHFSource == .custom ? legacyHFEndpoint : nil)
            ?? ""
        let initialSourceLanguage = WhisperLanguage.isSupported(storedSourceLanguage)
            ? storedSourceLanguage
            : WhisperLanguage.autoCode

        inputFiles = []
        autoCheckUpdates = defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? true
        appLanguage = AppLanguage(storedValue: defaults.string(forKey: Keys.appLanguage))
        outputDirectoryPath = defaults.string(forKey: Keys.outputDirectoryPath) ?? ""
        whisperCLIPath = initialWhisperCLIPath
        modelPath = initialModelPath
        accelerationMode = AccelerationMode(rawValue: storedAccelerationMode ?? "") ?? .gpuAndANE
        outputFormats = selectedFormats
        sourceLanguage = initialSourceLanguage
        translatesToEnglish = defaults.bool(forKey: Keys.translatesToEnglish)
        usesTextContext = defaults.bool(forKey: Keys.usesTextContext)
        advancedOptionsDisplayMode = AdvancedOptionsDisplayMode(
            rawValue: defaults.string(forKey: Keys.advancedOptionsDisplayMode) ?? ""
        ) ?? .autoCollapse
        vadSettings = storedVADSettings
        translationSettings = initialTranslationSettings
        huggingFaceDownloadSource = initialHFSource
        customHuggingFaceEndpoint = initialCustomHFEndpoint
        if storedHFSource == nil {
            defaults.set(initialHFSource.rawValue, forKey: Keys.huggingFaceDownloadSource)
        }

        logs = [
            L.tr("log.default_model"),
            L.tr("log.audio_preprocessor_switched"),
            L.tr("log.coreml_auto"),
        ]
        srtAutoAddedForTranslation = initialSrtAutoAddedForTranslation
        defaults.set(srtAutoAddedForTranslation, forKey: Keys.srtAutoAddedForTranslation)

        // Resolution stays a runtime overlay: UserDefaults only ever holds what
        // the user explicitly picked, so a launch-time guess is never silently
        // persisted over the stored setting.

        loadHistoryFromStore()
        refreshVADCLICapability()
        loadProviderState()
        refreshTranscriptionModels()

        // First launch: only switch translation on when we actually have a
        // provider (typically imported from AITrans). Without one, a fresh
        // install must still be able to transcribe.
        if storedTranslationSettings == nil, !providers.isEmpty {
            translationSettings.isEnabled = true
        }

        if autoCheckUpdates {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.autoCheckUpdates else { return }
                self.checkForUpdates(manual: false)
            }
        }

        #if DEBUG
        if ProcessInfo.processInfo.environment["TRANS2_DEBUG_CHECK_UPDATES"] == "1" {
            checkForUpdates()
        }
        #endif

        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["TRANS2_DEBUG_TRANSLATION_TIMING"],
           let timing = TranslationTiming(rawValue: raw) {
            translationSettings.timing = timing
        }
        if let suffix = ProcessInfo.processInfo.environment["TRANS2_DEBUG_TRANSLATION_SUFFIX"],
           !suffix.isEmpty {
            translationSettings.suffix = suffix
        }
        #endif
    }

    var logsText: String {
        logs.joined(separator: "\n")
    }

    var canStart: Bool {
        startDisabledReason == nil && !isScanningMedia
    }

    var taskPlan: TaskPlan {
        TaskPlan(
            inputs: inputFiles,
            translation: translationSettings,
            outputFormats: outputFormats
        )
    }

    /// Context-aware privacy copy for the current task settings. Media stays
    /// local; online translation sends only subtitle text to the provider.
    var privacySummary: String {
        guard translationSettings.isEnabled else {
            return L.tr("privacy.all_local")
        }
        switch translationSettings.backend {
        case .ollama:
            return L.tr("privacy.all_local")
        case .api:
            if let provider = activeProvider {
                if !inputFiles.isEmpty, taskPlan.mediaInputCount == 0 {
                    return L.tr("privacy.online_subtitles_summary", provider.name)
                }
                return L.tr("privacy.online_api", provider.name)
            }
            return L.tr("privacy.online_unconfigured")
        }
    }

    /// Short, task-aware badge for the workbench header. The longer
    /// `privacySummary` stays in the bottom bar and sidebar footer.
    var privacyBadgeText: String {
        guard translationSettings.isEnabled else {
            return L.tr("privacy.badge.local")
        }
        switch translationSettings.backend {
        case .ollama:
            return L.tr("privacy.badge.local")
        case .api:
            if !inputFiles.isEmpty, taskPlan.mediaInputCount == 0 {
                return L.tr("privacy.badge.online_subtitles")
            }
            return L.tr("privacy.badge.online_translation")
        }
    }

    var privacyBadgeSystemImage: String {
        translationSettings.isEnabled && translationSettings.backend == .api
            ? "globe"
            : "lock.shield"
    }

    /// CLI / model are blockers; a missing Core ML encoder is only an
    /// optional-capability hint (GPU fallback), never a start blocker.
    var blockingRuntimeComponents: Set<RuntimeComponent> {
        // A subtitle-only queue never invokes whisper, so a missing model or
        // CLI must not block it (or paint a scary setup screen).
        if !inputFiles.isEmpty && inputMediaFiles.isEmpty { return [] }
        if selectedTranscriptionEngine == .qwen3ASR {
            return selectedQwenModelIsAvailable ? [] : [.model]
        }
        return missingRuntimeComponents.subtracting([.coreMLEncoder])
    }

    var hasResolvableWhisperCLI: Bool {
        !resolvedWhisperCLIPath.isEmpty
    }

    var hasResolvableModel: Bool {
        !resolvedModelPath.isEmpty
    }

    var selectedTranscriptionModel: TranscriptionModelOption? {
        availableTranscriptionModels.first { $0.id == selectedTranscriptionModelID }
            ?? availableTranscriptionModels.first
    }

    var selectedTranscriptionEngine: TranscriptionEngine {
        selectedTranscriptionModel?.engine ?? .whisper
    }

    var qwenModelDownloadProgress: Double? {
        guard let total = qwenModelDownloadTotalBytes, total > 0 else { return nil }
        return min(max(Double(qwenModelDownloadedBytes) / Double(total), 0), 1)
    }

    private var selectedQwenModel: TranscriptionModelOption? {
        guard let selected = selectedTranscriptionModel, selected.engine == .qwen3ASR else {
            return nil
        }
        return selected
    }

    private var selectedQwenModelIsAvailable: Bool {
        guard let selected = selectedQwenModel else { return false }
        return FileManager.default.fileExists(atPath: selected.path)
    }

    var mainContentState: MainContentState {
        TaskPresentation.mainContent(
            isRunning: isRunning,
            isCancelling: isCancelling,
            isDownloadingRuntime: isDownloadingRuntime || isDownloadingVADModel,
            activePhase: activePhase,
            lastOutcome: lastOutcome,
            inputCount: inputFiles.count,
            blockingRuntimeComponents: blockingRuntimeComponents,
            vadModelMissing: (vadSettings.isEnabled || selectedTranscriptionEngine == .qwen3ASR)
                && resolvedVADModelPath.isEmpty,
            vadModelPath: VADModelResolver.downloadedModelURL.path
        )
    }

    var startDisabledReason: StartDisabledReason? {
        let usesQwen = selectedTranscriptionEngine == .qwen3ASR
        let needsVAD = usesQwen || vadSettings.isEnabled
        return TaskPresentation.startDisabledReason(
            isRunning: isRunning,
            isDownloadingRuntime: isDownloadingRuntime || isDownloadingVADModel || isDownloadingQwenModel,
            inputCount: inputFiles.count,
            hasWhisperCLI: usesQwen ? true : hasResolvableWhisperCLI,
            hasModel: usesQwen ? selectedQwenModelIsAvailable : hasResolvableModel,
            outputFormatCount: outputFormats.count,
            vadEnabled: needsVAD,
            hasVADModel: !needsVAD || !resolvedVADModelPath.isEmpty,
            vadCLICapability: usesQwen ? .supported : vadCLICapability,
            translationEnabled: translationSettings.isEnabled,
            hasTranslationProvider: translationSettings.backend == .ollama || activeProvider != nil,
            translationProviderHasKey: translationSettings.backend == .ollama
                || (activeProvider.map { !$0.requiresKey || activeProviderHasKey } ?? false),
            translationModelReady: translationModelName.isEmpty == false,
            hasMediaInputs: !inputMediaFiles.isEmpty
        )
    }

    enum QueueFileState {
        case working, done, noSpeech, failed
    }

    func queueState(for url: URL) -> QueueFileState? {
        switch runFileResults[url]?.state {
        case .working: return .working
        case .done: return .done
        case .noSpeech: return .noSpeech
        case .failed: return .failed
        default: return nil
        }
    }

    var expectedOutputFiles: [URL] {
        let plan = outputPlan(inputs: inputFiles, directoryPath: outputDirectoryPath,
                              formats: outputFormats, translation: translationSettings)
        return inputFiles.flatMap { plan[$0]?.files ?? [] }
    }

    private func outputPlan(
        inputs: [URL], directoryPath: String, formats: Set<OutputFormat>, translation: TranslationSettings
    ) -> [URL: PlannedFileOutputs] {
        let path = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let directory = path.isEmpty ? nil : URL(fileURLWithPath: PathResolver.expandingTilde(path))
        return OutputPaths.plan(
            for: inputs, outputDirectory: directory,
            formats: translation.isEnabled ? formats.union([.srt]) : formats, translation: translation
        )
    }

    // MARK: - Updates

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    func checkForUpdates(manual: Bool = true) {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        updateStatusText = L.tr("settings.checking_updates")

        Task {
            defer { isCheckingForUpdates = false }
            do {
                let checker = UpdateChecker()
                if let info = try await checker.check() {
                    updateInfo = info
                    updateStatusText = ""
                } else {
                    updateInfo = nil
                    updateStatusText = L.tr("settings.up_to_date", appVersion)
                }
            } catch {
                updateInfo = nil
                if manual {
                    updateStatusText = error.localizedDescription
                } else {
                    updateStatusText = ""
                }
            }
        }
    }

    func downloadUpdate() {
        guard let updateInfo, !isDownloadingUpdate else { return }
        isDownloadingUpdate = true
        updateStatusText = L.tr("settings.downloading_update")

        Task {
            defer { isDownloadingUpdate = false }
            do {
                let file = try await UpdateDownloader.download(updateInfo)
                downloadedUpdate = file
                updateStatusText = L.tr("settings.update_downloaded", file.path)
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } catch {
                updateStatusText = error.localizedDescription
            }
        }
    }

    func openUpdatePage() {
        guard let url = updateInfo?.pageURL else { return }
        NSWorkspace.shared.open(url)
    }

    func revealDownloadedUpdate() {
        guard let url = downloadedUpdate, FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Translation configuration

    var activeProvider: Provider? {
        guard let activeProviderID else { return nil }
        return providers.first { $0.id == activeProviderID }
    }

    /// Media goes through whisper; `.srt` inputs skip straight to translation.
    var inputMediaFiles: [URL] {
        inputFiles.filter { $0.pathExtension.lowercased() != "srt" }
    }

    var inputSubtitleFiles: [URL] {
        inputFiles.filter { $0.pathExtension.lowercased() == "srt" }
    }

    /// The model that will translate: the active provider's model for API
    /// backends, the configured Ollama tag otherwise.
    var translationModelName: String {
        switch translationSettings.backend {
        case .api:
            return activeProvider?.model.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        case .ollama:
            return translationSettings.ollamaModel.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var translationSummary: String {
        guard translationSettings.isEnabled else { return L.tr("common.off") }
        let target = translationSettings.targetLanguage.displayName
        switch translationSettings.backend {
        case .api:
            guard let provider = activeProvider, !translationModelName.isEmpty else {
                return L.tr("translation.summary.unconfigured", target)
            }
            return L.tr("translation.summary.api", provider.name, translationModelName, target)
        case .ollama:
            return L.tr("translation.summary.ollama", translationModelName, target)
        }
    }

    /// Refresh the cached key availability without reading the secret file
    /// from every SwiftUI body evaluation.
    private func refreshActiveProviderKeyAvailability() {
        guard let provider = activeProvider else {
            activeProviderHasKey = false
            return
        }
        guard provider.requiresKey else {
            activeProviderHasKey = true
            return
        }
        let hydrated = try? providerStore.hydrate(provider)
        let key = hydrated?.apiKey.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        activeProviderHasKey = !key.isEmpty
    }

    private func loadProviderState() {
        defer { refreshActiveProviderKeyAvailability() }
        do {
            try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            try providerStore.load(from: providersFileURL)
            try providerStore.migratePlaintextKeys(to: providersFileURL)
            providers = providerStore.providers
            activeProviderID = providerStore.activeID
            // A providers file without an "active" entry still has a sensible
            // default: the first one. Persist it so the picker agrees with the
            // model that will actually be used.
            if activeProviderID == nil, let first = providers.first {
                try providerStore.setActive(id: first.id)
                try providerStore.save(to: providersFileURL)
                activeProviderID = providerStore.activeID
            }
        } catch {
            appendLog(L.tr("translation.log.provider_load_failed", error.localizedDescription))
            return
        }
        // First launch after installing Trans2: reuse the providers the user
        // already configured in AITrans instead of asking for the key again.
        if providers.isEmpty {
            _ = importProvidersFromAITrans(announce: false)
        }
    }

    func providerForEditing(_ provider: Provider) -> Provider {
        do {
            return try providerStore.hydrate(provider)
        } catch {
            appendLog(L.tr("translation.log.provider_key_failed", error.localizedDescription))
            return provider
        }
    }

    @discardableResult
    func saveProvider(_ provider: Provider, activate: Bool) -> Provider? {
        do {
            let saved = try providerStore.upsert(provider, activate: activate)
            try providerStore.save(to: providersFileURL)
            providers = providerStore.providers
            activeProviderID = providerStore.activeID
            refreshActiveProviderKeyAvailability()
            return saved
        } catch {
            appendLog(L.tr("translation.log.provider_save_failed", error.localizedDescription))
            return nil
        }
    }

    @discardableResult
    func deleteProvider(id: String) -> Bool {
        do {
            try providerStore.delete(id: id)
            try providerStore.save(to: providersFileURL)
            providers = providerStore.providers
            activeProviderID = providerStore.activeID
            refreshActiveProviderKeyAvailability()
            return true
        } catch {
            appendLog(L.tr("translation.log.provider_delete_failed", error.localizedDescription))
            return false
        }
    }

    @discardableResult
    func clearProviderKey(id: String) -> Bool {
        do {
            try providerStore.clearSecret(for: id)
            providers = providerStore.providers
            refreshActiveProviderKeyAvailability()
            return true
        } catch {
            appendLog(L.tr("translation.log.provider_key_clear_failed", error.localizedDescription))
            return false
        }
    }

    func setActiveProvider(id: String) {
        do {
            try providerStore.setActive(id: id)
            try providerStore.save(to: providersFileURL)
            activeProviderID = providerStore.activeID
            refreshActiveProviderKeyAvailability()
        } catch {
            appendLog(L.tr("translation.log.provider_save_failed", error.localizedDescription))
        }
    }

    /// Reads AITrans' own Application Support folder (providers.json plus the
    /// 0600 secrets.json) and copies every provider, keys included.
    @discardableResult
    func importProvidersFromAITrans(announce: Bool = true) -> Int {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "AITrans", directoryHint: .isDirectory)
        let providersURL = directory.appending(path: "providers.json")
        let secretsURL = directory.appending(path: "secrets.json")
        guard FileManager.default.fileExists(atPath: providersURL.path) else {
            if announce { appendLog(L.tr("translation.log.import_nothing")) }
            return 0
        }

        let source = ProviderStore(secrets: FileSecretStore(path: secretsURL))
        do {
            try source.load(from: providersURL)
            var imported = 0
            for provider in source.providers {
                var hydrated = provider
                if hydrated.apiKey.isEmpty {
                    hydrated.apiKey = (try? source.hydrate(provider))?.apiKey ?? ""
                }
                _ = try providerStore.upsert(hydrated, activate: providerStore.activeID == nil)
                imported += 1
            }
            try providerStore.save(to: providersFileURL)
            providers = providerStore.providers
            activeProviderID = providerStore.activeID
            refreshActiveProviderKeyAvailability()
            if announce {
                appendLog(L.tr("translation.log.imported", imported))
            }
            return imported
        } catch {
            appendLog(L.tr("translation.log.import_failed", error.localizedDescription))
            return 0
        }
    }

    func testProvider(_ provider: Provider) async -> String {
        let hydrated = providerForEditing(provider)
        var base = hydrated.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: "\(base)/models") else { return L.tr("translation.test.invalid_url") }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !hydrated.apiKey.isEmpty {
            request.setValue("Bearer \(hydrated.apiKey)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return L.tr("translation.test.ok") }
            if status == 401 || status == 403 { return L.tr("translation.test.auth", status) }
            if status == 404 { return L.tr("translation.test.no_models") }
            let body = String(decoding: data.prefix(160), as: UTF8.self)
            return "HTTP \(status)\(body.isEmpty ? "" : "：\(body)")"
        } catch {
            if ChatClient.isAppTransportSecurityError(error) {
                return L.tr("translation.test.ats")
            }
            return L.tr("translation.test.failed", error.localizedDescription)
        }
    }

    func refreshVADCLICapability() {
        vadCLICheckTask?.cancel()
        let path = resolvedWhisperCLIPath
        guard !path.isEmpty else {
            vadCLICapability = .unsupported
            return
        }
        vadCLICapability = .checking
        vadCLICheckTask = Task { [weak self] in
            let supported = await WhisperCLICapabilityChecker.shared.supportsVAD(at: path)
            guard !Task.isCancelled, let self, self.resolvedWhisperCLIPath == path else { return }
            self.vadCLICapability = supported ? .supported : .unsupported
        }
    }

    var downloadProgress: Double? {
        guard let totalBytes = downloadTotalBytes, totalBytes > 0, downloadedBytes > 0 else { return nil }
        return min(Double(downloadedBytes) / Double(totalBytes), 1.0)
    }

    var isBusy: Bool {
        isRunning || isDownloadingRuntime || isDownloadingVADModel || isScanningMedia
    }

    var outputDirectoryDisplayText: String {
        let trimmed = outputDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if let firstInput = inputFiles.first {
            return L.tr("display.follow_input_dir", firstInput.deletingLastPathComponent().path)
        }
        return L.tr("display.follow_input_default")
    }

    var configurationLooksReady: Bool {
        !resolvedModelPath.isEmpty &&
        !resolvedWhisperCLIPath.isEmpty
    }

    var missingRuntimeComponents: Set<RuntimeComponent> {
        runtimeComponentsMissing(whisperCLIPath: whisperCLIPath, modelPath: modelPath)
    }

    var resolvedVADModelPath: String {
        VADModelResolver.resolve(vadSettings.modelPath, searchRoots: vadModelSearchRoots)
    }

    var hasResolvableVADModel: Bool { !resolvedVADModelPath.isEmpty }

    var hasHuggingFaceEnvironmentOverride: Bool {
        huggingFaceEnvironment[HuggingFaceEndpoint.environmentVariableName] != nil
    }

    var resolvedHuggingFaceBaseURL: URL? {
        HuggingFaceEndpoint.resolved(
            source: huggingFaceDownloadSource,
            customValue: customHuggingFaceEndpoint,
            environment: huggingFaceEnvironment
        )
    }

    var isHuggingFaceEndpointInvalid: Bool { resolvedHuggingFaceBaseURL == nil }

    var canDownloadRuntimeAssets: Bool {
        !isBusy && !isHuggingFaceEndpointInvalid
    }

    var huggingFaceEndpointDisplayText: String {
        resolvedHuggingFaceBaseURL?.absoluteString ?? L.tr("hf.endpoint.invalid")
    }

    /// The path currently used at runtime; automatic discovery remains an overlay
    /// and is never written back into the user's explicit setting.
    var vadModelDisplayPath: String {
        let configuredPath = vadSettings.modelPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !configuredPath.isEmpty { return PathResolver.expandingTilde(configuredPath) }
        return resolvedVADModelPath
    }

    var isVADModelUsingAutomaticPath: Bool {
        vadSettings.modelPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var downloadableRuntimeComponents: Set<RuntimeComponent> {
        missingRuntimeComponents.subtracting([.whisperCLI])
    }

    var runtimeDownloadPromptTitle: String {
        L.tr("alert.runtime_missing_title")
    }

    var runtimeDownloadPromptMessage: String {
        downloadableRuntimeComponents.isEmpty ? "" : L.tr("alert.runtime_missing_message_model")
    }

    var accelerationSummary: String {
        let resolvedWhisperCLIPath = self.resolvedWhisperCLIPath
        guard !resolvedWhisperCLIPath.isEmpty else {
            return L.tr("summary.runtime_missing_cli")
        }

        let resolvedModelPath = self.resolvedModelPath
        guard !resolvedModelPath.isEmpty else {
            return L.tr("summary.model_assets_missing")
        }

        let modelURL = URL(fileURLWithPath: resolvedModelPath)
        let coreMLURL = OutputPaths.coreMLModelURL(for: modelURL)
        let hasCoreML = FileManager.default.fileExists(atPath: coreMLURL.path)

        if accelerationMode == .gpuAndANE && !hasCoreML {
            return L.tr("summary.coreml_missing_download")
        }
        if accelerationMode == .gpuAndANE && hasCoreML {
            return L.tr("summary.mode_gpu_ane")
        }
        if hasCoreML {
            return L.tr("summary.mode_pure_gpu_coreml_present")
        }
        return L.tr("summary.mode_pure_gpu")
    }

    var accelerationDetail: String {
        switch accelerationMode {
        case .pureGPU:
            return L.tr("detail.pure_gpu")
        case .gpuAndANE:
            return L.tr("detail.gpu_ane")
        }
    }

    func chooseInputFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = PanelHelper.supportedMediaTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        guard panel.runModal() == .OK else { return }
        addMediaURLs(panel.urls)
    }

    func addMediaURLs(_ urls: [URL]) {
        // P0.1: a started batch executes a frozen snapshot; adding files mid-run
        // would desync the visible queue from that snapshot, so additions are
        // rejected until the batch ends.
        guard !isRunning, !isScanningMedia else { return }
        guard !urls.isEmpty else { return }
        mediaFeedbackClearTask?.cancel()
        mediaFeedbackClearTask = nil
        isScanningMedia = true
        mediaAdditionFeedbackIsWarning = false
        mediaAdditionFeedback = L.tr("media.scanning")
        statusText = L.tr("media.scanning")
        mediaScanTask = Task { [weak self] in
            await self?.completeMediaAdditionScan(urls)
        }
    }

    /// Awaits the one active scan; also provides a deterministic completion
    /// point for state-level tests without sleeps or polling.
    func waitForMediaScan() async {
        await mediaScanTask?.value
    }

    private func completeMediaAdditionScan(_ urls: [URL]) async {
        defer {
            isScanningMedia = false
            mediaScanTask = nil
        }
        let expanded = await mediaURLExpander(urls)
        guard !expanded.isEmpty else {
            mediaAdditionFeedbackIsWarning = true
            mediaAdditionFeedback = L.tr("media.no_supported_files")
            scheduleMediaFeedbackClear()
            return
        }
        let additions = PanelHelper.mediaFileAdditions(from: expanded, existing: inputFiles)
        guard !additions.isEmpty else {
            mediaAdditionFeedbackIsWarning = true
            mediaAdditionFeedback = L.tr("media.no_new_files")
            scheduleMediaFeedbackClear()
            return
        }
        inputFiles.append(contentsOf: additions)
        if outputDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            outputDirectoryPath = ""
        }
        mediaAdditionFeedbackIsWarning = false
        mediaAdditionFeedback = L.tr("media.added_count", additions.count)
        scheduleMediaFeedbackClear()
    }

    /// The "Added N files" confirmation should not permanently replace the
    /// current readiness/blocker line in the bottom bar.
    private func scheduleMediaFeedbackClear() {
        mediaFeedbackClearTask?.cancel()
        let feedback = mediaAdditionFeedback
        let delay = mediaFeedbackDisplayDuration
        mediaFeedbackClearTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self,
                  self.mediaAdditionFeedback == feedback else { return }
            self.mediaAdditionFeedback = ""
            self.mediaAdditionFeedbackIsWarning = false
            self.mediaFeedbackClearTask = nil
        }
    }

    func clearInputFiles() {
        guard !isBusy else { return }
        mediaFeedbackClearTask?.cancel()
        mediaFeedbackClearTask = nil
        mediaAdditionFeedback = ""
        mediaAdditionFeedbackIsWarning = false
        inputFiles.removeAll()
    }

    func removeInputFile(_ url: URL) {
        guard !isBusy else { return }
        inputFiles.removeAll { $0 == url }
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        outputDirectoryPath = url.path
    }

    func chooseWhisperCLI() {
        if let url = PanelHelper.chooseBinary() {
            whisperCLIPath = url.path
            PathResolver.invalidateCaches()
        }
    }

    func chooseModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.nameFieldStringValue = "ggml-large-v3-turbo.bin"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        modelPath = url.path
        PathResolver.invalidateCaches()
    }

    // MARK: - Transcription model discovery

    /// Re-scan local Qwen3-ASR GGUF files and rebuild the selector. An explicit
    /// saved choice wins; otherwise prefer 1.7B, then the existing Whisper
    /// model, and only then the smaller 0.6B model.
    func refreshTranscriptionModels(showMessage: Bool = false) {
        let options = TranscriptionModelScanner.scan(
            whisperModelPath: resolvedModelPath,
            manualPaths: manualTranscriptionModelPaths
        )
        availableTranscriptionModels = options

        let stored = defaults.string(forKey: Keys.selectedTranscriptionModelID) ?? ""
        if options.contains(where: { $0.id == stored }) {
            selectedTranscriptionModelID = stored
        } else if let preferred = TranscriptionModelScanner.preferredModelID(in: options) {
            selectedTranscriptionModelID = preferred
            defaults.set(preferred, forKey: Keys.selectedTranscriptionModelID)
        } else {
            selectedTranscriptionModelID = ""
            defaults.removeObject(forKey: Keys.selectedTranscriptionModelID)
        }

        if showMessage {
            let qwenCount = options.filter { $0.engine == .qwen3ASR }.count
            transcriptionModelScanMessage = qwenCount > 0
                ? L.tr("model.scan.found", qwenCount)
                : L.tr("model.scan.none")
        }
    }

    func scanLocalTranscriptionModels() {
        refreshTranscriptionModels(showMessage: true)
    }

    func selectTranscriptionModel(id: String) {
        guard availableTranscriptionModels.contains(where: { $0.id == id }) else { return }
        selectedTranscriptionModelID = id
        defaults.set(id, forKey: Keys.selectedTranscriptionModelID)
    }

    /// Add a manually typed Qwen GGUF path, persist it, and select it. Returns
    /// a localized error for the inline field, or nil after success.
    @discardableResult
    func addManualTranscriptionModel(path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return L.tr("model.error.empty_path") }
        let url = URL(fileURLWithPath: PathResolver.expandingTilde(trimmed)).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return L.tr("model.error.missing_file", url.path)
        }
        guard let option = TranscriptionModelScanner.inspectQwenModel(path: url.path) else {
            return L.tr("model.error.not_qwen", url.lastPathComponent)
        }

        var paths = manualTranscriptionModelPaths
        if !paths.contains(url.path) {
            paths.append(url.path)
            manualTranscriptionModelPaths = paths
        }
        refreshTranscriptionModels()
        selectTranscriptionModel(id: option.id)
        transcriptionModelScanMessage = L.tr("model.manual.added", option.name)
        return nil
    }

    func chooseQwenModelFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gguf")].compactMap { $0 }
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.nameFieldStringValue = "Qwen3-ASR-1.7B-Q5_K_M.gguf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let error = addManualTranscriptionModel(path: url.path) {
            transcriptionModelScanMessage = error
        }
    }

    func downloadQwenModel(_ option: QwenModelDownloadOption) {
        guard !isDownloadingQwenModel else { return }
        guard let baseURL = resolvedHuggingFaceBaseURL else {
            transcriptionModelScanMessage = L.tr("hf.endpoint.invalid")
            return
        }
        isDownloadingQwenModel = true
        qwenModelDownloadedBytes = 0
        qwenModelDownloadTotalBytes = option.expectedBytes
        qwenModelDownloadStatus = L.tr("status.qwen_downloading", option.name)
        statusText = qwenModelDownloadStatus
        qwenModelDownloadTask = Task { [weak self] in
            await self?.installQwenModel(option, baseURL: baseURL)
        }
    }

    func cancelQwenModelDownload() {
        guard isDownloadingQwenModel else { return }
        qwenModelDownloadTask?.cancel()
    }

    private func installQwenModel(_ option: QwenModelDownloadOption, baseURL: URL) async {
        do {
            let path = try await RuntimeInstaller.installQwenModel(option, baseURL: baseURL) { [weak self] event in
                await MainActor.run {
                    guard let self else { return }
                    switch event {
                    case .status(let status):
                        self.qwenModelDownloadStatus = status
                        self.statusText = status
                    case .log(let line):
                        self.appendLog(line)
                    case .progress(let bytes, let total):
                        self.qwenModelDownloadedBytes = bytes
                        if let total { self.qwenModelDownloadTotalBytes = total }
                    }
                }
            }
            PathResolver.invalidateCaches()
            refreshTranscriptionModels()
            let url = URL(fileURLWithPath: path).standardizedFileURL
            selectTranscriptionModel(id: "qwen:\(url.path)")
            transcriptionModelScanMessage = L.tr("model.download.complete", option.name)
            statusText = L.tr("status.runtime_ready")
        } catch is CancellationError {
            qwenModelDownloadStatus = L.tr("status.download_cancelled")
            statusText = qwenModelDownloadStatus
        } catch {
            appendLog(error.localizedDescription)
            qwenModelDownloadStatus = L.tr("status.runtime_download_failed")
            statusText = qwenModelDownloadStatus
            transcriptionModelScanMessage = error.localizedDescription
        }
        isDownloadingQwenModel = false
        qwenModelDownloadTask = nil
    }

    private var manualTranscriptionModelPaths: [String] {
        get { defaults.stringArray(forKey: Keys.manualTranscriptionModelPaths) ?? [] }
        set { defaults.set(newValue, forKey: Keys.manualTranscriptionModelPaths) }
    }

    func chooseVADModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.nameFieldStringValue = VADModelResolver.fileName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        vadSettings.modelPath = url.path
    }

    func restoreAutomaticVADModel() {
        vadSettings.modelPath = ""
    }

    func resetVADTuningDefaults() {
        var reset = vadSettings
        let defaults = VADSettings.default
        reset.threshold = defaults.threshold
        reset.minSpeechDurationMs = defaults.minSpeechDurationMs
        reset.minSilenceDurationMs = defaults.minSilenceDurationMs
        reset.speechPadMs = defaults.speechPadMs
        vadSettings = reset
    }

    func downloadVADModel() {
        guard !isBusy else { return }
        guard resolvedHuggingFaceBaseURL != nil else {
            statusText = L.tr("hf.endpoint.invalid")
            return
        }
        vadDownloadTask = Task { [weak self] in await self?.installVADModel() }
    }

    func cancelVADModelDownload() {
        vadDownloadTask?.cancel()
    }

    func waitForVADDownload() async {
        await vadDownloadTask?.value
    }

    func openOutputDirectory() {
        let directoryPath = resolvedOutputDirectoryPath(for: inputFiles.first)
        guard !directoryPath.isEmpty else { return }
        let directory = URL(fileURLWithPath: directoryPath)
        NSWorkspace.shared.open(directory)
    }

    func openProjectREADME() {
        let bundledREADME = Bundle.main.resourceURL?.appending(path: "README.md")
        let readmeURL = bundledREADME.flatMap {
            FileManager.default.fileExists(atPath: $0.path) ? $0 : nil
        } ?? PathResolver.projectRoot.appending(path: "README.md")
        guard FileManager.default.fileExists(atPath: readmeURL.path) else { return }
        NSWorkspace.shared.open(readmeURL)
    }

    func refreshLocalizedContent() {
        store(appLanguage.rawValue, forKey: Keys.appLanguage)

        if !isRunning && !isDownloadingRuntime {
            statusText = ""
            currentStageDescription = ""
            logs = [
                L.tr("log.default_model"),
                L.tr("log.audio_preprocessor_switched"),
                L.tr("log.coreml_auto"),
            ]
        }

        objectWillChange.send()
    }

    func promptToDownloadMissingRuntimeIfNeeded() {
        guard !hasPresentedInitialRuntimePrompt else { return }
        hasPresentedInitialRuntimePrompt = true
        promptToDownloadMissingRuntime(force: false)
    }

    func promptToDownloadMissingRuntime(force: Bool) {
        guard !isDownloadingRuntime else { return }
        guard !downloadableRuntimeComponents.isEmpty else { return }
        if force || !isRuntimeDownloadPromptPresented {
            isRuntimeDownloadPromptPresented = true
        }
    }

    func dismissRuntimeDownloadPrompt() {
        isRuntimeDownloadPromptPresented = false
    }

    func startRuntimeDownload() {
        guard !isBusy else { return }
        guard resolvedHuggingFaceBaseURL != nil else {
            statusText = L.tr("hf.endpoint.invalid")
            return
        }
        let missing = downloadableRuntimeComponents
        guard !missing.isEmpty else { return }

        isRuntimeDownloadPromptPresented = false

        runtimeDownloadTask = Task { [weak self] in
            await self?.downloadMissingRuntime(missing)
        }
    }

    func cancelRuntimeDownload() {
        guard isDownloadingRuntime else { return }
        runtimeDownloadTask?.cancel()
    }

    func cancelActiveDownload() {
        switch TaskPresentation.activeDownload(
            isDownloadingRuntime: isDownloadingRuntime,
            isDownloadingVADModel: isDownloadingVADModel
        ) {
        case .runtime: cancelRuntimeDownload()
        case .vadModel: cancelVADModelDownload()
        case nil: break
        }
    }

    func setFormat(_ format: OutputFormat, enabled: Bool) {
        if !enabled, format == .srt, translationSettings.isEnabled {
            return
        }
        if enabled {
            outputFormats.insert(format)
            return
        }
        if outputFormats.count > 1 {
            outputFormats.remove(format)
        }
    }

    func startTranscription() {
        guard canStart else {
            promptToDownloadMissingRuntime(force: true)
            return
        }

        translationSettings.sanitize()

        // Resolve the translation model once, before the frozen snapshot is
        // taken: a missing key should stop the batch here, not after the
        // (possibly hour-long) transcription has already finished.
        var translationProvider: Provider?
        if translationSettings.isEnabled {
            switch translationSettings.backend {
            case .api:
                guard let selected = activeProvider else {
                    statusText = L.tr("translation.error.no_provider")
                    appendLog(L.tr("translation.error.no_provider"))
                    return
                }
                do {
                    translationProvider = try providerStore.hydrate(selected)
                } catch {
                    statusText = L.tr("translation.log.provider_key_failed", error.localizedDescription)
                    return
                }
                if translationProvider?.requiresKey == true,
                   translationProvider?.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                    statusText = L.tr("translation.error.missing_key", selected.name)
                    appendLog(L.tr("translation.error.missing_key", selected.name))
                    return
                }
                if translationModelName.isEmpty {
                    statusText = L.tr("translation.error.missing_model")
                    return
                }
            case .ollama:
                if translationModelName.isEmpty {
                    statusText = L.tr("translation.error.missing_model")
                    return
                }
            }
        }

        let hasMediaInputs = !inputMediaFiles.isEmpty
        let selectedModel = selectedTranscriptionModel
        let usesQwen = selectedModel?.engine == .qwen3ASR
        let resolvedWhisperCLIPath = hasMediaInputs && !usesQwen ? self.resolvedWhisperCLIPath : ""
        let resolvedModelPath = hasMediaInputs && !usesQwen ? self.resolvedModelPath : ""
        let qwenModelPath = hasMediaInputs && usesQwen ? (selectedModel?.path ?? "") : ""

        // Translation consumes SRT; force the format for this run without
        // rewriting the user's export selection.
        var runFormats = outputFormats
        if translationSettings.isEnabled {
            runFormats.insert(.srt)
        }

        let snapshot = AppConfigurationSnapshot(
            inputFiles: inputFiles,
            outputDirectoryPath: outputDirectoryPath,
            whisperCLIPath: resolvedWhisperCLIPath,
            modelPath: resolvedModelPath,
            accelerationMode: accelerationMode,
            outputFormats: runFormats,
            sourceLanguage: sourceLanguage,
            translatesToEnglish: translatesToEnglish,
            usesTextContext: usesTextContext,
            transcriptionEngine: usesQwen ? .qwen3ASR : .whisper,
            qwenModelPath: qwenModelPath,
            vadSettings: {
                var settings = vadSettings
                if settings.isEnabled || usesQwen { settings.modelPath = resolvedVADModelPath }
                return settings
            }(),
            translation: translationSettings,
            translationProvider: translationProvider,
            translationModel: translationModelName
        )

        // A new batch starts from a clean terminal slate; the previous run's
        // outcome must not leak into this one's result view.
        lastOutcome = nil
        lastRunOutputFiles = []
        selectedResultFileID = nil
        activeCueProgress = nil
        lastRunDuration = nil
        runFileResults = Dictionary(
            inputFiles.map { ($0, RunFileResult()) }, uniquingKeysWith: { first, _ in first }
        )
        lastRunTranslationWasEnabled = translationSettings.isEnabled
        lastRunTranslationTarget = translationSettings.targetLanguage
        let plan = TaskPlan(
            inputs: snapshot.inputFiles,
            translation: snapshot.translation,
            outputFormats: snapshot.outputFormats
        )
        lastRunTaskKind = plan.kind
        lastRunTranscriptionEngine = usesQwen ? .qwen3ASR : .whisper
        activeSnapshot = snapshot

        let outputs = outputPlan(inputs: snapshot.inputFiles, directoryPath: snapshot.outputDirectoryPath,
                                 formats: snapshot.outputFormats, translation: snapshot.translation)
        isRunning = true
        transcriptionTask = Task {
            await runTranscription(snapshot, outputs: outputs)
        }
    }

    func waitForTranscription() async {
        await transcriptionTask?.value
    }

    func retryTranscriptionWithoutVAD() {
        guard vadSettings.isEnabled, case .noSpeech? = lastOutcome else { return }
        vadSettings.isEnabled = false
        dismissOutcome()
        startTranscription()
    }

    /// Leaves the terminal-result view without starting anything (used by
    /// "New Task" / "Adjust Options"); queue and settings are preserved.
    func dismissOutcome() {
        lastOutcome = nil
        // A new setup pass should not show the previous run's per-file
        // badges. The queue and options stay, but the next run starts clean.
        runFileResults = [:]
    }

    func selectResultFile(id: URL?) {
        guard let id, lastRunOutputFiles.contains(id) else { return }
        selectedResultFileID = id
    }

    /// Reveals the confirmed result file the user is looking at: the selected
    /// SRT preview when one exists, otherwise the selected output from the
    /// actual reported files.
    func revealSelectedResultInFinder() {
        let candidates: [URL?] = [selectedPreviewFileID, selectedResultFileID, lastRunOutputFiles.first]
        for candidate in candidates {
            if let url = candidate, FileManager.default.fileExists(atPath: url.path) {
                revealOutputFileInFinder(url)
                return
            }
        }
    }

    func revealOutputFileInFinder(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Opens the folder of the currently selected result so the whole batch
    /// is one click away after a run.
    func openOutputFolderForResult() {
        let candidates: [URL?] = [selectedPreviewFileID, selectedResultFileID, lastRunOutputFiles.first]
        guard let url = candidates.compactMap({ $0 }).first else { return }
        NSWorkspace.shared.open(url.deletingLastPathComponent())
    }

    func cancelTranscription() {
        guard isRunning, !isCancelling else { return }
        isCancelling = true
        transcriptionTask?.cancel()
    }

    private func runTranscription(
        _ snapshot: AppConfigurationSnapshot, outputs: [URL: PlannedFileOutputs]
    ) async {
        keepAwakeToken = KeepAwakeController.acquire(reason: KeepAwakeController.batchReason)
        let notifier = completionNotifier
        Task { await notifier.prepareForRun() }
        let runStartedAt = Date()
        self.runStartedAt = runStartedAt
        activeCueProgress = nil
        clearPreviews()
        liveSegments = []
        logs.removeAll()
        statusText = L.tr("status.preparing_start")
        overallProgress = 0
        currentFileProgress = 0
        currentInputID = nil
        currentStageDescription = ""
        currentTranscriptionProgress = 0
        activePhase = .preparingInputs(currentIndex: 0, total: snapshot.inputFiles.count)
        runEffectiveMode = nil
        runCoreMLStatus = .notRequested

        let mediaInputs = snapshot.inputFiles.filter { $0.pathExtension.lowercased() != "srt" }
        let subtitleInputs = snapshot.inputFiles.filter { $0.pathExtension.lowercased() == "srt" }
        let hasMedia = !mediaInputs.isEmpty
        let usesQwen = snapshot.transcriptionEngine == .qwen3ASR
        let modelPlan: RuntimeModelPlan?
        var wasCancelled = false

        if hasMedia {
            do {
                if snapshot.vadSettings.isEnabled || usesQwen {
                    let vadURL = URL(fileURLWithPath: PathResolver.expandingTilde(snapshot.vadSettings.modelPath))
                    guard VADModelResolver.isValidModel(at: vadURL) else {
                        throw VADModelResolutionError.missing(vadURL.path)
                    }
                }
                if usesQwen {
                    modelPlan = nil
                } else {
                    modelPlan = try RuntimeModelResolver.prepare(
                        modelPath: snapshot.modelPath,
                        requestedMode: snapshot.accelerationMode
                    )
                }
            } catch {
                for input in mediaInputs {
                    recordFailure(error.localizedDescription, for: input)
                }
                modelPlan = nil
            }
        } else {
            modelPlan = nil
        }
        let awaitsCoreMLConfirmation = hasMedia
            && !usesQwen
            && snapshot.accelerationMode == .gpuAndANE
            && (modelPlan?.coreMLAvailable ?? false)
        runCoreMLStatus = awaitsCoreMLConfirmation ? .loading : .notRequested
        runEffectiveMode = awaitsCoreMLConfirmation ? nil : .pureGPU

        appendLog(L.tr("log.start_files", snapshot.inputFiles.count))
        if !subtitleInputs.isEmpty {
            appendLog(L.tr("translation.log.subtitle_inputs", subtitleInputs.count))
        }
        if let modelPlan {
            appendLog(L.tr("log.requested_mode", snapshot.accelerationMode.title))
            appendLog(L.tr("log.expected_mode", modelPlan.effectiveMode.title))
            appendLog(L.tr("log.text_context", snapshot.usesTextContext ? L.tr("log.enabled") : L.tr("log.disabled")))
            appendLog(L.tr("log.vad_enabled", snapshot.vadSettings.isEnabled ? L.tr("log.enabled") : L.tr("log.disabled")))
            if snapshot.vadSettings.isEnabled {
                let vadModelName = URL(fileURLWithPath: snapshot.vadSettings.modelPath).lastPathComponent
                appendLog(L.tr("log.vad_model", vadModelName, snapshot.vadSettings.modelPath))
                appendLog(L.tr("log.vad_threshold", snapshot.vadSettings.threshold))
                appendLog(L.tr("log.vad_min_speech", Int64(snapshot.vadSettings.minSpeechDurationMs)))
                appendLog(L.tr("log.vad_min_silence", Int64(snapshot.vadSettings.minSilenceDurationMs)))
                appendLog(L.tr("log.vad_speech_pad", Int64(snapshot.vadSettings.speechPadMs)))
            }
            appendLog(L.tr("log.model_path", modelPlan.originalModelPath))
            if modelPlan.executionModelPath != modelPlan.originalModelPath {
                appendLog(L.tr("log.runtime_model_path", modelPlan.executionModelPath))
            }
            appendLog(L.tr("log.coreml_encoder", modelPlan.coreMLAvailable ? modelPlan.coreMLModelPath : L.tr("log.not_found")))
            for note in modelPlan.notes {
                appendLog(note)
            }
        } else if usesQwen {
            appendLog(L.tr("log.qwen_model_path", snapshot.qwenModelPath))
            let vadModelName = URL(fileURLWithPath: snapshot.vadSettings.modelPath).lastPathComponent
            appendLog(L.tr("log.vad_model", vadModelName, snapshot.vadSettings.modelPath))
            appendLog(L.tr("log.qwen_vad_segmentation"))
            appendLog(L.tr("log.vad_threshold", snapshot.vadSettings.threshold))
            appendLog(L.tr("log.vad_min_speech", Int64(snapshot.vadSettings.minSpeechDurationMs)))
            appendLog(L.tr("log.vad_min_silence", Int64(snapshot.vadSettings.minSilenceDurationMs)))
            appendLog(L.tr("log.vad_speech_pad", Int64(snapshot.vadSettings.speechPadMs)))
        }
        if snapshot.outputDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendLog(L.tr("log.output_directory_follow"))
        } else {
            appendLog(L.tr("log.output_directory", PathResolver.expandingTilde(snapshot.outputDirectoryPath)))
        }
        if hasMedia {
            appendLog(L.tr("log.output_formats", snapshot.outputFormats.map(\.rawValue).sorted().joined(separator: ", ")))
        }

        let batchInputs = mediaInputs.compactMap { input -> BatchTranscriptionInput? in
            guard let prefix = outputs[input]?.transcriptionPrefix else { return nil }
            return BatchTranscriptionInput(
                inputURL: input, outputDirectory: prefix.deletingLastPathComponent(), outputPrefix: prefix
            )
        }

        do {
            try Task.checkCancellation()
            var context: TranslationContext?
            var translationSetupFailure: String?
            if snapshot.translation.isEnabled {
                do {
                    context = try await makeTranslationContext(snapshot)
                    if let context {
                        appendLog(L.tr("translation.log.config", context.summary))
                        appendLog(L.tr("translation.log.output_mode", snapshot.translation.outputMode.title))
                        appendLog(L.tr("translation.log.polish", snapshot.translation.polish ? L.tr("log.enabled") : L.tr("log.disabled")))
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    translationSetupFailure = error.localizedDescription
                }
            } else if !subtitleInputs.isEmpty {
                appendLog(L.tr("translation.log.subtitles_skipped", subtitleInputs.count))
                for input in subtitleInputs { runFileResults[input]?.state = .skipped }
            }

            let canTranscribeMedia = hasMedia
                && (usesQwen ? !snapshot.qwenModelPath.isEmpty : modelPlan != nil)
            if canTranscribeMedia, let context, snapshot.translation.timing == .duringTranscription {
                try await transcribeAndTranslatePipelined(
                    batchInputs: batchInputs, subtitleInputs: subtitleInputs, outputs: outputs,
                    modelPlan: modelPlan, context: context, snapshot: snapshot,
                    awaitsCoreMLConfirmation: awaitsCoreMLConfirmation
                )
            } else {
                if canTranscribeMedia {
                    try await transcribe(
                        batchInputs, modelPlan: modelPlan, snapshot: snapshot,
                        awaitsCoreMLConfirmation: awaitsCoreMLConfirmation
                    )
                }

                let jobs = (mediaInputs + subtitleInputs).compactMap { input -> TranslationJob? in
                    translationJob(for: input, outputs: outputs)
                }
                if let context {
                    let startProgress = batchInputs.isEmpty ? 0.0 : 0.85
                    for (index, job) in jobs.enumerated() {
                        activePhase = .translatingFiles(currentIndex: index, totalFiles: jobs.count)
                        currentInputID = job.input
                        currentStageDescription = L.tr("stage.translating")
                        currentFileProgress = 0
                        statusText = L.tr("translation.status.file", index + 1, jobs.count, job.input.lastPathComponent)
                        try await translate(job, context: context, progress: (startProgress, index, jobs.count))
                    }
                } else if let translationSetupFailure {
                    for job in jobs { recordFailure(translationSetupFailure, for: job.input) }
                }
            }
            try Task.checkCancellation()
        } catch is CancellationError {
            wasCancelled = true
            appendLog(L.tr("log.cancelled"))
        } catch {
            for input in snapshot.inputFiles where runFileResults[input]?.state == .pending
                || runFileResults[input]?.state == .working {
                recordFailure(error.localizedDescription, for: input)
            }
        }

        if wasCancelled {
            for input in snapshot.inputFiles where runFileResults[input]?.state == .pending
                || runFileResults[input]?.state == .working {
                runFileResults[input]?.state = .cancelled
            }
        }
        await finishRun(snapshot, batchInputs: batchInputs, startedAt: runStartedAt, cancelled: wasCancelled)
    }

    private func finishRun(
        _ snapshot: AppConfigurationSnapshot, batchInputs: [BatchTranscriptionInput],
        startedAt: Date, cancelled: Bool
    ) async {
        let results = snapshot.inputFiles.compactMap { runFileResults[$0] }
        let outputFiles = results.flatMap { $0.transcription?.outputFiles ?? [] }
            + results.compactMap { $0.translation?.outputURL }
        let successful = results.filter { $0.state == .done }.count
        let failures = results.compactMap(\.failure)
        let noSpeech = snapshot.inputFiles.filter { runFileResults[$0]?.state == .noSpeech }
        let recordedInputs = batchInputs.filter { runFileResults[$0.inputURL]?.transcription?.outputFiles.isEmpty == false }
        recordHistoryEntries(
            reports: recordedInputs.compactMap { runFileResults[$0.inputURL]?.transcription },
            inputFiles: recordedInputs.map(\.inputURL),
            outputDirectories: recordedInputs.map(\.outputDirectory),
            durationSeconds: Date().timeIntervalSince(startedAt)
        )
        lastRunOutputFiles = outputFiles
        selectedResultFileID = results.compactMap { $0.translation?.outputURL }.first ?? outputFiles.first
        installPreviewFiles(snapshot.inputFiles.compactMap { input in
            guard let result = runFileResults[input] else { return nil }
            return result.translation?.outputURL
                ?? result.transcription?.outputFiles.first { $0.pathExtension.lowercased() == "srt" }
        })

        if cancelled {
            lastOutcome = .cancelled
            statusText = L.tr("status.cancelled")
            currentStageDescription = statusText
        } else {
            currentFileProgress = 1
            overallProgress = 1
            if let firstFailure = failures.first {
                if successful > 0 || !outputFiles.isEmpty {
                    lastOutcome = .partiallySucceeded(
                        successCount: successful, failureCount: failures.count, outputFiles: outputFiles
                    )
                } else {
                    lastOutcome = .failed(summary: firstFailure)
                }
                statusText = L.tr("log.completed_summary", successful, failures.count)
                currentStageDescription = L.tr("stage.processing_finished")
            } else if !noSpeech.isEmpty {
                lastOutcome = .noSpeech(fileNames: noSpeech.map(\.lastPathComponent), outputFiles: outputFiles)
                statusText = L.tr("result.no_speech.bar", noSpeech.count)
                currentStageDescription = L.tr("result.no_speech.title")
            } else {
                lastOutcome = .succeeded(inputFileCount: successful, outputFiles: outputFiles)
                statusText = lastTranslationFailureCount > 0
                    ? L.tr("translation.status.completed_with_failures", lastTranslationFailureCount)
                    : L.tr("log.completed_summary", successful, 0)
                currentStageDescription = L.tr("stage.all_done")
            }
        }
        await finishTranscriptionRun(
            successCount: successful, failureCount: failures.count, noSpeechCount: noSpeech.count,
            wasCancelled: cancelled
        )
    }

    private func recordFailure(_ reason: String, for input: URL) {
        runFileResults[input]?.state = .failed(reason)
        appendLog(L.tr("log.input_failed", input.path, reason))
    }

    // MARK: - Translation stage

    private func makeTranslationContext(_ snapshot: AppConfigurationSnapshot) async throws -> TranslationContext {
        let settings = snapshot.translation
        switch settings.backend {
        case .api:
            guard let provider = snapshot.translationProvider else {
                throw TranslationError.noProvider
            }
            let client = ChatClient(
                baseURL: provider.baseURL,
                apiKey: provider.apiKey,
                model: snapshot.translationModel,
                policy: RetryPolicy(retries: settings.apiRetries)
            )
            return TranslationContext(
                settings: settings,
                client: client,
                providerName: provider.name,
                modelName: snapshot.translationModel
            )
        case .ollama:
            statusText = L.tr("translation.status.checking_ollama")
            appendLog(L.tr("translation.log.ollama_check", settings.ollamaModel))
            try await OllamaService.ensureRunning()
            try await OllamaService.ensureModel(settings.ollamaModel)
            let client = OllamaClient(
                model: settings.ollamaModel,
                policy: RetryPolicy(retries: settings.ollamaRetries)
            )
            return TranslationContext(
                settings: settings,
                client: client,
                providerName: "Ollama",
                modelName: settings.ollamaModel
            )
        }
    }

    private func transcribe(
        _ inputs: [BatchTranscriptionInput],
        modelPlan: RuntimeModelPlan?,
        snapshot: AppConfigurationSnapshot,
        awaitsCoreMLConfirmation: Bool,
        pipelinePosition: (index: Int, count: Int)? = nil
    ) async throws {
        let transcribeWeight = snapshot.translation.isEnabled ? 0.85 : 1.0
        let onInputStageChange: @Sendable (Int, TranscriptionStage) async -> Void = { [weak self] index, stage in
            await self?.updateAudioPreparation(
                input: inputs[index].inputURL, index: index, count: inputs.count,
                fraction: stage == .preparing ? 0 : nil,
                stage: stage.description, pipelinePosition: pipelinePosition, weight: transcribeWeight
            )
        }
        let onInputAudioProgress: @Sendable (Int, Double) async -> Void = { [weak self] index, fraction in
            await self?.updateAudioPreparation(
                input: inputs[index].inputURL, index: index, count: inputs.count,
                fraction: fraction,
                stage: L.tr("stage.extracting_audio_progress", Int((fraction * 100).rounded())),
                pipelinePosition: pipelinePosition, weight: transcribeWeight
            )
        }
        let onInputFailure: @Sendable (Int, String) async -> Void = { [weak self] index, failure in
            await self?.recordFailure(failure, for: inputs[index].inputURL)
        }
        let onStageChange: @Sendable (TranscriptionStage) async -> Void = { [weak self] stage in
            await self?.updateTranscriptionStage(
                stage, inputs: inputs, pipelinePosition: pipelinePosition, weight: transcribeWeight
            )
        }
        let onLog: @Sendable (String) async -> Void = { [weak self] line in
            await self?.recordTranscriptionLog(line, expectsCoreML: awaitsCoreMLConfirmation)
        }
        let onTranscriptionProgress: @Sendable (Double) async -> Void = { [weak self] progress in
            await self?.updateTranscriptionProgress(
                progress, pipelinePosition: pipelinePosition, weight: transcribeWeight
            )
        }
        let onSegment: @Sendable (TranscriptSegment) async -> Void = { [weak self] segment in
            await self?.appendLiveSegment(segment)
        }

        let reports: [TranscriptionReport]
        if snapshot.transcriptionEngine == .qwen3ASR {
            reports = try await QwenTranscriptionService().transcribeBatch(
                inputs: inputs,
                qwenModelPath: snapshot.qwenModelPath,
                vadModelPath: snapshot.vadSettings.modelPath,
                vadSettings: snapshot.vadSettings,
                formats: snapshot.outputFormats,
                sourceLanguage: snapshot.sourceLanguage,
                onInputStageChange: onInputStageChange,
                onInputAudioProgress: onInputAudioProgress,
                onInputFailure: onInputFailure,
                onStageChange: onStageChange,
                onLog: onLog,
                onTranscriptionProgress: onTranscriptionProgress,
                onSegment: onSegment
            )
        } else if let modelPlan {
            reports = try await TranscriptionService().transcribeBatch(
                inputs: inputs,
                whisperCLIPath: snapshot.whisperCLIPath,
                modelPath: modelPlan.executionModelPath,
                formats: snapshot.outputFormats,
                sourceLanguage: snapshot.sourceLanguage,
                translatesToEnglish: snapshot.translatesToEnglish,
                usesTextContext: snapshot.usesTextContext,
                vadSettings: snapshot.vadSettings,
                onInputStageChange: onInputStageChange,
                onInputAudioProgress: onInputAudioProgress,
                onInputFailure: onInputFailure,
                onStageChange: onStageChange,
                onLog: onLog,
                onTranscriptionProgress: onTranscriptionProgress,
                onSegment: onSegment
            )
        } else {
            return
        }
        if let report = reports.first(where: { !$0.whisperCommand.isEmpty }) {
            appendLog(L.tr(
                snapshot.transcriptionEngine == .qwen3ASR ? "log.qwen_command" : "log.whisper_command",
                report.whisperCommand
            ))
        }
        for (input, report) in zip(inputs, reports) {
            let id = input.inputURL
            runFileResults[id]?.transcription = report
            if report.failure != nil { continue }
            if (snapshot.vadSettings.isEnabled || snapshot.transcriptionEngine == .qwen3ASR),
               !report.containsTranscriptContent {
                runFileResults[id]?.state = .noSpeech
                appendLog(L.tr("log.vad_no_speech_file", id.lastPathComponent))
            } else {
                runFileResults[id]?.state = snapshot.translation.isEnabled ? .pending : .done
            }
            appendLog(L.tr("log.completed_file", id.lastPathComponent))
            appendLog(L.tr("log.output_directory", input.outputDirectory.path))
            appendLog(L.tr("log.audio_preparation_command", report.audioPreparationCommand))
            if !report.outputFiles.isEmpty {
                appendLog(L.tr("log.generated_files"))
                for file in report.outputFiles { appendLog("  \(file.path)") }
            }
        }
    }

    private func updateAudioPreparation(
        input: URL, index: Int, count: Int, fraction: Double?, stage: String,
        pipelinePosition: (index: Int, count: Int)?, weight: Double
    ) {
        runFileResults[input]?.state = .working
        currentInputID = input
        currentStageDescription = stage
        currentFileProgress = fraction.map { 0.03 + 0.15 * $0 } ?? 0.03

        if let position = pipelinePosition {
            activePhase = .pipelined(currentIndex: position.index, totalFiles: position.count,
                                      translatedFiles: translatedFileCount)
            statusText = L.tr("pipeline.status.file", position.index + 1, position.count, translatedFileCount)
            updatePipelineProgress(position, fraction: currentFileProgress)
        } else {
            activePhase = .preparingInputs(currentIndex: index, total: count)
            statusText = L.tr("status.processing", index + 1, count)
            let preparation = (Double(index) + (currentFileProgress - 0.03) / 0.15) / Double(count)
            overallProgress = max(overallProgress, preparation * 0.18 * weight)
        }
    }

    private func updateTranscriptionStage(
        _ stage: TranscriptionStage, inputs: [BatchTranscriptionInput],
        pipelinePosition: (index: Int, count: Int)?, weight: Double
    ) {
        currentStageDescription = stage.description
        switch stage {
        case .transcribing:
            if pipelinePosition == nil {
                let activeFiles = inputs.filter { runFileResults[$0.inputURL]?.state == .working }
                activePhase = .transcribingBatch(totalFiles: activeFiles.count)
                statusText = L.tr("stage.transcribing_batch", activeFiles.count)
                currentInputID = activeFiles.count == 1 ? activeFiles.first?.inputURL : nil
            }
            currentFileProgress = 0.18
        case .finished:
            currentTranscriptionProgress = 1
            currentFileProgress = 1
            if let pipelinePosition {
                updatePipelineProgress(pipelinePosition, fraction: 1)
            } else {
                overallProgress = weight
            }
        default:
            break
        }
    }

    private func updateTranscriptionProgress(
        _ progress: Double, pipelinePosition: (index: Int, count: Int)?, weight: Double
    ) {
        currentTranscriptionProgress = progress
        currentStageDescription = L.tr("stage.transcribing_progress", Int(progress * 100))
        currentFileProgress = 0.18 + 0.82 * progress
        if let pipelinePosition {
            updatePipelineProgress(pipelinePosition, fraction: currentFileProgress)
        } else {
            overallProgress = max(overallProgress, currentFileProgress * weight)
        }
    }

    private func updatePipelineProgress(_ position: (index: Int, count: Int), fraction: Double) {
        let transcriptionProgress = (Double(position.index) + fraction) / Double(position.count)
        overallProgress = max(overallProgress, 0.85 * transcriptionProgress)
    }

    private func recordTranscriptionLog(_ line: String, expectsCoreML: Bool) {
        observeRuntimeAccelerationLog(line, expectedCoreML: expectsCoreML)
        appendLog(line)
    }

    private struct TranslationJob: Sendable {
        let input: URL
        let source: URL
        let destination: URL
    }

    private func translationJob(for input: URL, outputs: [URL: PlannedFileOutputs]) -> TranslationJob? {
        guard let result = runFileResults[input], result.failure == nil, result.state != .noSpeech,
              let output = outputs[input]?.translationFile else { return nil }

        if input.pathExtension.lowercased() == "srt" {
            return TranslationJob(input: input, source: input, destination: output)
        }
        guard let source = result.transcription?.outputFiles.first(where: { $0.pathExtension == "srt" }) else {
            return nil
        }
        return TranslationJob(input: input, source: source, destination: output)
    }

    private func transcribeAndTranslatePipelined(
        batchInputs: [BatchTranscriptionInput],
        subtitleInputs: [URL],
        outputs: [URL: PlannedFileOutputs],
        modelPlan: RuntimeModelPlan?,
        context: TranslationContext,
        snapshot: AppConfigurationSnapshot,
        awaitsCoreMLConfirmation: Bool
    ) async throws {
        let maxInFlight = context.settings.backend == .api ? 2 : 1
        let mediaCount = batchInputs.count
        let totalFiles = subtitleInputs.count + mediaCount

        try await withThrowingTaskGroup(of: Void.self) { group in
            var inFlight = 0
            var submitted = 0
            for index in 0..<totalFiles {
                try Task.checkCancellation()
                let input: URL
                if index < subtitleInputs.count {
                    input = subtitleInputs[index]
                } else {
                    let mediaIndex = index - subtitleInputs.count
                    let item = batchInputs[mediaIndex]
                    input = item.inputURL
                    try await transcribe(
                        [item], modelPlan: modelPlan, snapshot: snapshot,
                        awaitsCoreMLConfirmation: awaitsCoreMLConfirmation, pipelinePosition: (mediaIndex, mediaCount)
                    )
                }

                guard let job = translationJob(for: input, outputs: outputs) else { continue }
                if inFlight == maxInFlight {
                    try await group.next()
                    inFlight -= 1
                }
                try Task.checkCancellation()
                group.addTask { try await self.translate(job, context: context) }
                submitted += 1
                inFlight += 1
            }

            currentInputID = nil
            currentStageDescription = L.tr("stage.translating")
            while inFlight > 0 {
                let completed = submitted - inFlight
                activePhase = .translatingFiles(currentIndex: completed, totalFiles: submitted)
                statusText = L.tr("pipeline.status.wait", inFlight)
                overallProgress = 0.85 + 0.15 * Double(completed) / Double(submitted)
                try await group.next()
                inFlight -= 1
            }
        }
    }

    private func translate(
        _ job: TranslationJob,
        context: TranslationContext,
        progress: (start: Double, index: Int, total: Int)? = nil
    ) async throws {
        try Task.checkCancellation()
        let service = SRTTranslationService(client: context.client)
        let settings = context.settings
        let startedAt = runStartedAt
        runFileResults[job.input]?.state = .working
        appendLog(L.tr("translation.log.file", job.input.lastPathComponent))
        defer {
            if activeCueInputID == job.input {
                activeCueInputID = nil
                activeCueProgress = nil
            }
        }
        do {
            let outcome = try await service.translateFile(
                source: job.source,
                language: settings.targetLanguage,
                outputMode: settings.outputMode,
                polish: settings.polish,
                workers: settings.workers,
                polishWorkers: settings.backend == .api ? min(settings.workers, Spec.defaultPolishWorkers) : 1,
                plannedOutput: job.destination,
                onProgress: { [weak self] cue in
                    Task { @MainActor in
                        guard let self, self.runStartedAt == startedAt,
                              self.runFileResults[job.input]?.state == .working else { return }
                        self.updateCueProgress(cue, input: job.input, progress: progress)
                    }
                }
            )
            runFileResults[job.input]?.translation = outcome
            runFileResults[job.input]?.state = .done
            appendLog(L.tr("translation.log.done", outcome.outputURL.lastPathComponent,
                           outcome.translatedCount, outcome.cueCount))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            recordFailure(error.localizedDescription, for: job.input)
        }
    }

    private func updateCueProgress(
        _ cue: CueProgress, input: URL, progress: (start: Double, index: Int, total: Int)?
    ) {
        activeCueInputID = input
        activeCueProgress = CueProgress(
            fileName: input.lastPathComponent, stage: cue.stage, completed: cue.completed,
            total: cue.total, successCount: cue.successCount, errorCount: cue.errorCount
        )
        guard case .translatingFiles = activePhase else { return }
        currentInputID = input
        currentStageDescription = cue.stage == .translating
            ? L.tr("stage.translating_progress", cue.completed, cue.total)
            : L.tr("stage.polishing_progress", cue.completed, cue.total)
        currentFileProgress = cue.fraction
        if let progress {
            let fraction = (Double(progress.index) + cue.fraction) / Double(progress.total)
            overallProgress = max(overallProgress, progress.start + (1 - progress.start) * fraction)
        }
    }

    private func observeRuntimeAccelerationLog(_ line: String, expectedCoreML: Bool) {
        guard expectedCoreML, let signal = RuntimeAccelerationSignal.parse(line) else { return }
        switch signal {
        case .coreMLLoaded:
            runCoreMLStatus = .loaded
            runEffectiveMode = .gpuAndANE
            appendLog(L.tr("log.coreml_runtime_loaded"))
        case .coreMLFailed:
            runCoreMLStatus = .failed
            runEffectiveMode = .pureGPU
            appendLog(L.tr("log.coreml_runtime_failed"))
        }
    }

    private func installPreviewFiles(_ candidates: [URL]) {
        previewFiles = candidates.map { output in
            TranscriptPreviewFile(id: output, url: output, displayName: output.lastPathComponent)
        }
        guard let last = previewFiles.last else { return }
        selectedPreviewFileID = last.id
        loadPreviewSegments(for: last.id)
    }

    func selectPreviewFile(id: URL?) {
        guard id != selectedPreviewFileID else { return }
        selectedPreviewFileID = id
        loadPreviewSegments(for: id)
    }

    private func loadPreviewSegments(for fileID: URL?) {
        previewLoadGeneration += 1
        let generation = previewLoadGeneration
        guard let fileID, let file = previewFiles.first(where: { $0.id == fileID }) else {
            previewSegments = []
            isLoadingPreview = false
            return
        }
        let url = file.url
        isLoadingPreview = true
        previewSegments = []
        Task { [weak self] in
            let segments = await Self.readSegments(url: url)
            guard let self, generation == self.previewLoadGeneration else { return }
            self.previewSegments = segments
            self.isLoadingPreview = false
        }
    }

    /// Runs off the main actor (nonisolated async functions execute on the global
    /// executor); read failures yield an empty list so the UI shows a hint instead.
    private nonisolated static func readSegments(url: URL) async -> [TranscriptSegment] {
        (try? SRTParser.load(at: url)) ?? []
    }

    private func clearPreviews() {
        previewLoadGeneration += 1
        previewFiles = []
        selectedPreviewFileID = nil
        previewSegments = []
        isLoadingPreview = false
    }

    /// Hands the live section over to the static preview (or to nothing after a
    /// cancellation); the UI hides the live section once isRunning flips false.
    private func appendLiveSegment(_ segment: TranscriptSegment) {
        liveSegments = TranscriptPreview.appendCapped(
            segment,
            to: liveSegments,
            limit: TranscriptPreview.liveSegmentLimit
        )
    }

    // MARK: - History

    func revealHistoryEntryInFinder(_ entry: HistoryEntry) {
        if let firstOutputPath = entry.outputFilePaths.first,
           FileManager.default.fileExists(atPath: firstOutputPath) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: firstOutputPath)])
            return
        }

        let outputDirectory = URL(fileURLWithPath: entry.outputDirectoryPath)
        guard FileManager.default.fileExists(atPath: outputDirectory.path) else { return }
        NSWorkspace.shared.open(outputDirectory)
    }

    func clearHistory() {
        historyEntries = []
        let store = historyStore
        Task {
            await Self.eraseHistory(store: store)
        }
    }

    private func loadHistoryFromStore() {
        let store = historyStore
        Task { [weak self] in
            let entries = await Self.readHistory(store: store)
            self?.historyEntries = entries
        }
    }

    /// History is best-effort: recording failures are swallowed and the store
    /// is simply re-read so the published list matches what is on disk.
    private func recordHistoryEntries(
        reports: [TranscriptionReport],
        inputFiles: [URL],
        outputDirectories: [URL],
        durationSeconds: Double
    ) {
        guard !reports.isEmpty else { return }
        let entries = TranscriptionHistoryStore.makeEntries(
            reports: reports,
            inputFiles: inputFiles,
            outputDirectories: outputDirectories,
            durationSeconds: durationSeconds
        )
        let store = historyStore
        Task { [weak self] in
            let loaded = await Self.writeHistory(store: store, entries: entries)
            self?.historyEntries = loaded
        }
    }

    /// Runs off the main actor (nonisolated async functions execute on the
    /// global executor), keeping history file I/O out of the UI.
    private nonisolated static func readHistory(store: TranscriptionHistoryStore) async -> [HistoryEntry] {
        store.load()
    }

    private nonisolated static func writeHistory(store: TranscriptionHistoryStore, entries: [HistoryEntry]) async -> [HistoryEntry] {
        try? store.record(entries)
        return store.load()
    }

    private nonisolated static func eraseHistory(store: TranscriptionHistoryStore) async {
        try? store.clear()
    }

    /// The single funnel every run path (success/failure/cancel) flows through:
    /// releases the keep-awake assertion by dropping it and posts the completion
    /// notification unless the batch was cancelled.
    private func finishTranscriptionRun(
        successCount: Int = 0,
        failureCount: Int = 0,
        noSpeechCount: Int = 0,
        wasCancelled: Bool = false
    ) async {
        liveSegments = []
        if let startedAt = runStartedAt {
            lastRunDuration = Date().timeIntervalSince(startedAt)
        }
        runStartedAt = nil
        activeCueInputID = nil
        activeCueProgress = nil
        isRunning = false
        isCancelling = false
        transcriptionTask = nil
        keepAwakeToken = nil
        activePhase = nil
        activeSnapshot = nil
        runEffectiveMode = nil
        await completionNotifier.notifyBatchFinished(
            successCount: successCount,
            failureCount: failureCount,
            noSpeechCount: noSpeechCount,
            wasCancelled: wasCancelled
        )
    }

    private func downloadMissingRuntime(_ missing: Set<RuntimeComponent>) async {
        isDownloadingRuntime = true
        downloadedBytes = 0
        downloadTotalBytes = nil
        statusText = L.tr("status.runtime_preparing_download")
        appendLog(L.tr("log.runtime_download_start"))

        do {
            guard let baseURL = resolvedHuggingFaceBaseURL else { throw HuggingFaceDownloadError.invalidEndpoint }
            let result = try await RuntimeInstaller.install(missing: missing, baseURL: baseURL) { [weak self] event in
                await MainActor.run {
                    guard let self else { return }
                    switch event {
                    case .status(let status):
                        self.statusText = status
                    case .log(let line):
                        self.appendLog(line)
                    case .progress(let bytesDownloaded, let totalBytes):
                        self.downloadedBytes = bytesDownloaded
                        self.downloadTotalBytes = totalBytes
                    }
                }
            }

            // The installer placed new files on disk; cached resolution
            // results for unchanged inputs must not shadow them.
            PathResolver.invalidateCaches()

            if let modelPath = result.modelPath {
                self.modelPath = modelPath
            }

            statusText = L.tr("status.runtime_ready")
        } catch is CancellationError {
            statusText = L.tr("status.download_cancelled")
            appendLog(L.tr("log.download_cancelled"))
        } catch {
            appendLog(error.localizedDescription)
            statusText = L.tr("status.runtime_download_failed")
        }

        isDownloadingRuntime = false
        runtimeDownloadTask = nil
    }

    private func installVADModel() async {
        isDownloadingVADModel = true
        downloadedBytes = 0
        downloadTotalBytes = nil
        statusText = L.tr("status.runtime_preparing_download")
        do {
            guard let baseURL = resolvedHuggingFaceBaseURL else { throw HuggingFaceDownloadError.invalidEndpoint }
            let path = try await vadModelInstaller(baseURL) { [weak self] event in
                await MainActor.run {
                    guard let self else { return }
                    switch event {
                    case .status(let status): self.statusText = status
                    case .log(let line): self.logs.append(line)
                    case .progress(let bytes, let total):
                        self.downloadedBytes = bytes
                        self.downloadTotalBytes = total
                    }
                }
            }
            vadSettings.modelPath = ""
            guard !resolvedVADModelPath.isEmpty else {
                throw VADModelResolutionError.missing(path)
            }
            statusText = L.tr("status.runtime_ready")
        } catch is CancellationError {
            statusText = L.tr("status.download_cancelled")
        } catch {
            logs.append(error.localizedDescription)
            statusText = L.tr("status.runtime_download_failed")
        }
        isDownloadingVADModel = false
        vadDownloadTask = nil
    }

    private func appendLog(_ line: String) {
        logs.append(line)
    }

    private func runtimeComponentsMissing(whisperCLIPath: String, modelPath: String) -> Set<RuntimeComponent> {
        var missing = Set<RuntimeComponent>()
        let resolvedWhisperCLIPath = PathResolver.resolveWhisperCLIPath(whisperCLIPath)
        let resolvedModelPath = PathResolver.resolveModelPath(modelPath, whisperCLIPath: resolvedWhisperCLIPath)

        if resolvedWhisperCLIPath.isEmpty {
            missing.insert(.whisperCLI)
        }

        if resolvedModelPath.isEmpty {
            missing.insert(.model)
        }

        if !missing.contains(.model), accelerationMode == .gpuAndANE {
            let modelURL = URL(fileURLWithPath: resolvedModelPath)
            let coreMLURL = OutputPaths.coreMLModelURL(for: modelURL)
            if !FileManager.default.fileExists(atPath: coreMLURL.path) {
                missing.insert(.coreMLEncoder)
            }
        }

        return missing
    }

    private var providersFileURL: URL {
        supportDirectory.appending(path: "providers.json")
    }

    private func store(_ value: Any, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    private var resolvedWhisperCLIPath: String {
        PathResolver.resolveWhisperCLIPath(whisperCLIPath)
    }

    private var resolvedModelPath: String {
        PathResolver.resolveModelPath(modelPath, whisperCLIPath: resolvedWhisperCLIPath)
    }

    private func resolvedOutputDirectoryPath(for inputURL: URL?, overridePath: String? = nil) -> String {
        let trimmed = (overridePath ?? outputDirectoryPath).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return PathResolver.expandingTilde(trimmed)
        }
        if let inputURL {
            return inputURL.deletingLastPathComponent().path
        }
        return ""
    }
}

private enum Keys {
    static let appLanguage = "appLanguage"
    static let outputDirectoryPath = "outputDirectoryPath"
    static let whisperCLIPath = "whisperCLIPath"
    static let modelPath = "modelPath"
    static let accelerationMode = "accelerationMode"
    static let outputFormats = "outputFormats"
    static let sourceLanguage = "sourceLanguage"
    static let translatesToEnglish = "translatesToEnglish"
    static let usesTextContext = "usesTextContext"
    static let vadSettings = "vadSettings"
    static let huggingFaceDownloadSource = "huggingFaceDownloadSource"
    static let customHuggingFaceEndpoint = "customHuggingFaceEndpoint"
    static let translationSettings = "translationSettings"
    static let srtAutoAddedForTranslation = "srtAutoAddedForTranslation"
    static let autoCheckUpdates = "autoCheckUpdates"
    static let selectedTranscriptionModelID = "selectedTranscriptionModelID"
    static let manualTranscriptionModelPaths = "manualTranscriptionModelPaths"
    static let advancedOptionsDisplayMode = "advancedOptionsDisplayMode"
}

private enum HuggingFaceDownloadError: LocalizedError {
    case invalidEndpoint
    var errorDescription: String? { L.tr("hf.endpoint.invalid") }
}
