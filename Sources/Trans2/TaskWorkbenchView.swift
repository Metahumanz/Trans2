import SwiftUI
import TransCore

// MARK: - Workbench (setup state)

/// The task-level workspace. Every option that shapes the next run lives
/// here, directly in the window that shows the queue and the start button.
struct TaskWorkbenchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.workbenchLayoutMode) private var layoutMode
    let readiness: SetupReadiness
    let openSettings: (SettingsTab) -> Void

    private var isEmptyQueue: Bool {
        if case .emptyQueue = readiness { return true }
        return model.inputFiles.isEmpty
    }

    private var showsTranscriptionCard: Bool {
        model.inputFiles.isEmpty || model.taskPlan.mediaInputCount > 0
    }

    private var headerSubtitle: String {
        if layoutMode == .compact {
            return L.tr("workbench.compact_summary", model.inputFiles.count, model.expectedOutputFiles.count)
        }
        switch model.taskPlan.kind {
        case .translateOnly:
            return L.tr("workbench.subtitle.translate_only")
        case .transcribeOnly:
            return L.tr("workbench.subtitle.transcribe_only")
        case .transcribeAndTranslate:
            return L.tr("workbench.subtitle")
        case .nothing:
            return model.inputFiles.isEmpty
                ? L.tr("workbench.subtitle.empty")
                : L.tr("workbench.subtitle.nothing")
        }
    }

    private var lowerCardColumns: [GridItem] {
        if layoutMode == .compact {
            return [GridItem(.flexible(), spacing: 14)]
        }
        return [GridItem(.adaptive(minimum: 360), spacing: 14, alignment: .top)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if model.taskPlan.skippedSubtitleCount > 0 {
                    skippedSubtitlesBanner
                }
                if layoutMode == .wide {
                    // Wide layout: transcription and translation share the
                    // reading column; output settings live in the right rail
                    // together with the task preview, so the two shorter cards
                    // never sit side by side at mismatched heights.
                    if isEmptyQueue {
                        dropInvite
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        if showsTranscriptionCard {
                            TranscriptionTaskCard()
                        }
                        TranslationTaskCard(openSettings: openSettings)
                    }
                } else {
                    if layoutMode == .regular {
                        TaskPlanStrip()
                    }
                    if isEmptyQueue {
                        dropInvite
                    }
                    if showsTranscriptionCard {
                        TranscriptionTaskCard()
                    }
                    LazyVGrid(columns: lowerCardColumns, alignment: .leading, spacing: 14) {
                        TranslationTaskCard(openSettings: openSettings)
                            .frame(maxHeight: .infinity, alignment: .top)
                        OutputTaskCard()
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
            }
            .padding(.top, 24)
            .padding(.horizontal, layoutMode == .compact ? 20 : 28)
            .padding(.bottom, 24)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5, height: 5)
                    Text(L.tr("workbench.kicker"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                Text(model.taskPlan.title)
                    .font(.system(size: UITypographyScale.scaled(26), weight: .semibold))
                    .tracking(-0.3)
                Text(headerSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if layoutMode != .compact {
                Label(model.privacyBadgeText, systemImage: model.privacyBadgeSystemImage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.primary.opacity(0.035)))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.65))
                    )
                    .fixedSize()
                    .help(model.privacySummary)
            }
        }
    }

    private var dropInvite: some View {
        VStack(spacing: 8) {
            if model.isScanningMedia {
                ProgressView()
                Text(model.mediaAdditionFeedback)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "arrow.up.doc")
                    .font(.system(size: UITypographyScale.scaled(30)))
                    .foregroundStyle(.secondary)
                Text(L.tr("empty.drop.title"))
                    .font(.system(size: UITypographyScale.scaled(16), weight: .medium))
                Text(L.tr("empty.drop.detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    model.chooseInputFiles()
                } label: {
                    Label(L.tr("button.add_media"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
                if !model.mediaAdditionFeedback.isEmpty {
                    Text(model.mediaAdditionFeedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(Color.primary.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5]))
                .foregroundStyle(Color(nsColor: .separatorColor))
        )
    }

    private var skippedSubtitlesBanner: some View {
        HStack(alignment: .center, spacing: 10) {
            Label(
                L.tr("summary.subtitles_skipped", model.taskPlan.skippedSubtitleCount),
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(Color(nsColor: .systemOrange))
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(L.tr("workbench.enable_translation")) {
                model.translationSettings.isEnabled = true
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color(nsColor: .systemOrange).opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color(nsColor: .systemOrange).opacity(0.25))
        )
    }
}

// MARK: - Cards

private struct TranscriptionTaskCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var showsManualModelPath = false
    @State private var manualModelPath = ""
    @State private var manualModelPathError: String?

    private var runtimeReady: Bool {
        switch model.selectedTranscriptionEngine {
        case .whisper:
            return model.hasResolvableWhisperCLI && model.hasResolvableModel
        case .qwen3ASR:
            guard let selected = model.selectedTranscriptionModel,
                  FileManager.default.fileExists(atPath: selected.path)
            else { return false }
            return model.hasResolvableVADModel
        }
    }

    private var fieldColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 230), spacing: 14, alignment: .top)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WorkbenchCardHeader(
                icon: "waveform",
                title: L.tr("sidebar.section.transcribe"),
                subtitle: L.tr("workbench.transcribe.subtitle")
            ) {
                HStack(spacing: 6) {
                    StatusDot(color: runtimeReady
                        ? Color(nsColor: .systemGreen)
                        : Color(nsColor: .systemOrange))
                    Text(runtimeReady
                        ? L.tr(model.selectedTranscriptionEngine == .qwen3ASR
                            ? "workbench.qwen_ready" : "workbench.whisper_ready")
                        : L.tr(model.selectedTranscriptionEngine == .qwen3ASR
                            ? "workbench.qwen_missing" : "workbench.whisper_missing"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
            }

            modelSelector
            if !runtimeReady && model.selectedTranscriptionEngine == .whisper {
                runtimeNotice
            }

            LazyVGrid(columns: fieldColumns, alignment: .leading, spacing: 12) {
                WorkbenchField(L.tr("label.audio_language")) {
                    Picker("", selection: $model.sourceLanguage) {
                        Text(WhisperLanguage.auto.displayName).tag(WhisperLanguage.autoCode)
                        ForEach(WhisperLanguage.common) { language in
                            Text(language.displayName).tag(language.code)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if model.selectedTranscriptionEngine == .whisper {
                    WorkbenchField(L.tr("toggle.translate_to_english")) {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("", isOn: $model.translatesToEnglish)
                                .labelsHidden()
                            Text(L.tr("hint.translate_to_english"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if model.selectedTranscriptionEngine == .qwen3ASR {
                qwenVADInfoRow
            } else {
                vadRow
                if model.vadSettings.isEnabled {
                    vadStatusRow
                }
            }

            WorkbenchAdvancedSection(
                title: L.tr("workbench.advanced_transcribe"),
                summary: L.tr(model.selectedTranscriptionEngine == .qwen3ASR
                    ? "workbench.qwen_advanced_note_short" : "workbench.advanced_note")
            ) {
                Group {
                    if model.selectedTranscriptionEngine == .qwen3ASR {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(L.tr("workbench.qwen_advanced_note"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            vadAdvancedControls
                        }
                    } else {
                        advancedControls
                    }
                }
            }
        }
        .workbenchCard()
        .disabled(model.isBusy)
    }

    private var modelSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L.tr("workbench.model_selector.title"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Menu {
                    modelMenuContent
                } label: {
                    modelMenuLabel
                }
                .menuStyle(.borderlessButton)
                .frame(maxWidth: .infinity)
            }

            if let selected = model.selectedTranscriptionModel {
                HStack(spacing: 6) {
                    Image(systemName: "doc")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(URL(fileURLWithPath: selected.path).lastPathComponent)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(selected.path)
                    Spacer(minLength: 6)
                    if selected.engine == .whisper {
                        Button(L.tr("workbench.choose_model")) {
                            model.chooseModel()
                        }
                        .controlSize(.small)
                    }
                }
            }

            if model.availableTranscriptionModels.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L.tr("workbench.model_selector.empty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button {
                            model.downloadQwenModel(.large)
                        } label: {
                            Label(
                                L.tr("workbench.model_selector.download_recommended", QwenModelDownloadOption.large.detail),
                                systemImage: "arrow.down.circle"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.isDownloadingQwenModel)
                        Button(L.tr("workbench.model_selector.manual")) {
                            showsManualModelPath.toggle()
                            manualModelPathError = nil
                        }
                        .controlSize(.small)
                    }
                }
            }

            if model.isDownloadingQwenModel {
                qwenDownloadProgress
            }

            if !model.transcriptionModelScanMessage.isEmpty {
                Text(model.transcriptionModelScanMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if showsManualModelPath {
                manualModelPathEditor
            }
        }
    }

    private var modelMenuLabel: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.caption)
                .foregroundStyle(Color.accentColor)
            if let selected = model.selectedTranscriptionModel {
                Text(selected.name)
                    .font(.system(size: UITypographyScale.scaled(13), weight: .medium))
                    .lineLimit(1)
                if let badge = selected.badge {
                    Text(badge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                Text(selected.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text(L.tr("workbench.model_selector.choose"))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6))
        )
    }

    @ViewBuilder private var modelMenuContent: some View {
        ForEach(model.availableTranscriptionModels) { option in
            Button {
                model.selectTranscriptionModel(id: option.id)
                manualModelPathError = nil
            } label: {
                Text((option.id == model.selectedTranscriptionModelID ? "✓ " : "") + option.name
                    + (option.badge.map { " · \($0)" } ?? ""))
            }
        }
        if !model.availableTranscriptionModels.isEmpty {
            Divider()
        }
        Button(L.tr("workbench.model_selector.scan")) {
            model.scanLocalTranscriptionModels()
        }
        Button(L.tr("workbench.model_selector.manual")) {
            showsManualModelPath.toggle()
            manualModelPathError = nil
        }
        Divider()
        ForEach(QwenModelDownloadOption.all) { option in
            Button(L.tr("workbench.model_selector.download_option", option.name, option.detail)) {
                model.downloadQwenModel(option)
            }
            .disabled(model.isDownloadingQwenModel)
        }
    }

    private var qwenDownloadProgress: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(model.qwenModelDownloadStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button(L.tr("button.cancel_download")) {
                    model.cancelQwenModelDownload()
                }
                .controlSize(.small)
            }
            if let progress = model.qwenModelDownloadProgress {
                ProgressView(value: progress)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.5))
        )
    }

    private var manualModelPathEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.tr("workbench.model_selector.manual_title"))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField(L.tr("workbench.model_selector.manual_placeholder"), text: $manualModelPath)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                    .onSubmit { applyManualModelPath() }
                Button(L.tr("workbench.model_selector.use_path")) {
                    applyManualModelPath()
                }
                .controlSize(.small)
                Button(L.tr("workbench.model_selector.browse")) {
                    model.chooseQwenModelFile()
                }
                .controlSize(.small)
            }
            if let manualModelPathError {
                Text(manualModelPathError)
                    .font(.caption2)
                    .foregroundStyle(Color(nsColor: .systemOrange))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(L.tr("workbench.model_selector.manual_hint"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.primary.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.5))
        )
    }

    private func applyManualModelPath() {
        if let error = model.addManualTranscriptionModel(path: manualModelPath) {
            manualModelPathError = error
        } else {
            manualModelPathError = nil
            manualModelPath = ""
            showsManualModelPath = false
        }
    }

    private var qwenVADInfoRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "scissors")
                    .foregroundStyle(Color.accentColor)
                Text(L.tr("workbench.qwen_vad_title"))
                    .font(.callout)
                Spacer(minLength: 8)
                Text(L.tr("workbench.qwen_vad_badge"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(L.tr("workbench.qwen_vad_hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            vadStatusRow
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.primary.opacity(0.03))
        )
    }

    private var runtimeNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.hasResolvableWhisperCLI {
                HStack(spacing: 8) {
                    Label(L.tr("missing.cli.title"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemOrange))
                    Spacer(minLength: 8)
                    Button(L.tr("missing.choose_cli")) { model.chooseWhisperCLI() }
                        .controlSize(.small)
                }
            }
            if !model.hasResolvableModel {
                HStack(spacing: 8) {
                    Label(L.tr("missing.model.title"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemOrange))
                    Spacer(minLength: 8)
                    Button(L.tr("missing.choose_existing_model")) { model.chooseModel() }
                        .controlSize(.small)
                }
                HStack(spacing: 8) {
                    Button(L.tr("missing.download_default_model")) {
                        model.startRuntimeDownload()
                    }
                    .controlSize(.small)
                    .disabled(!model.canDownloadRuntimeAssets)
                    Text(L.tr("privacy.download"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .systemOrange).opacity(0.08))
        )
    }

    private var vadRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.tr("vad.enable"))
                    .font(.callout)
                Text(L.tr("workbench.vad_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $model.vadSettings.isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L.tr("vad.enable"))
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.primary.opacity(0.03))
        )
    }

    private var vadStatusRow: some View {
        HStack(spacing: 8) {
            StatusDot(color: model.hasResolvableVADModel
                ? Color(nsColor: .systemGreen)
                : Color(nsColor: .systemOrange))
            Text(model.hasResolvableVADModel
                ? L.tr("vad.model_available", URL(fileURLWithPath: model.resolvedVADModelPath).lastPathComponent)
                : L.tr("vad.model_missing_short"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if !model.hasResolvableVADModel {
                Button(L.tr("vad.download")) { model.downloadVADModel() }
                    .controlSize(.small)
                    .disabled(!model.canDownloadRuntimeAssets)
            }
        }
    }

    private var advancedControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.vadSettings.isEnabled {
                vadAdvancedControls
                Divider()
            }

            Toggle(L.tr("text_context.title"), isOn: $model.usesTextContext)
                .font(.callout)
            Text(L.tr("text_context.hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(L.tr("label.acceleration_mode"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(L.tr("label.acceleration_mode"), selection: $model.accelerationMode) {
                    ForEach(AccelerationMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360, alignment: .leading)
                Text(model.accelerationDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.accelerationSummary)
                    .font(.caption)
                    .foregroundStyle(model.configurationLooksReady
                        ? AnyShapeStyle(.secondary)
                        : AnyShapeStyle(Color(nsColor: .systemOrange)))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Shared by Whisper (when VAD is enabled) and Qwen3-ASR (where VAD is
    /// mandatory for SRT timestamps). The values are frozen into the run
    /// snapshot and now reach both transcription engines.
    private var vadAdvancedControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                alignment: .leading,
                spacing: 12
            ) {
                vadDurationSlider(
                    title: L.tr("vad.threshold"),
                    value: thresholdBinding,
                    range: 0...1,
                    step: 0.05,
                    display: String(format: "%.2f", model.vadSettings.threshold)
                )
                vadDurationSlider(
                    title: L.tr("vad.min_speech"),
                    value: $model.vadSettings.minSpeechDurationMs,
                    range: 0...2_000,
                    step: 50
                )
                vadDurationSlider(
                    title: L.tr("vad.min_silence"),
                    value: $model.vadSettings.minSilenceDurationMs,
                    range: 0...2_000,
                    step: 50
                )
                vadDurationSlider(
                    title: L.tr("vad.speech_pad"),
                    value: $model.vadSettings.speechPadMs,
                    range: 0...1_000,
                    step: 25
                )
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(L.tr("vad.shared_note"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(L.tr("vad.reset_defaults")) {
                    model.resetVADTuningDefaults()
                }
                .buttonStyle(.link)
                .font(.caption)
                .disabled(model.vadSettings.tuningIsDefault)
            }
        }
    }

    private var thresholdBinding: Binding<Double> {
        Binding(
            get: { model.vadSettings.threshold },
            set: { model.vadSettings.threshold = $0 }
        )
    }

    private func vadDurationSlider(
        title: String,
        value: Binding<Int>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        vadDurationSlider(
            title: title,
            value: Binding(
                get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = Int($0.rounded()) }
            ),
            range: range,
            step: step,
            display: L.tr("vad.milliseconds", Int64(value.wrappedValue))
        )
    }

    private func vadDurationSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        display: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(display)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}

private struct TranslationTaskCard: View {
    @EnvironmentObject private var model: AppModel
    let openSettings: (SettingsTab) -> Void

    private var pairColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 155), spacing: 12, alignment: .top)]
    }

    private var serviceColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 170), spacing: 12, alignment: .top)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WorkbenchCardHeader(
                icon: "character.book.closed",
                title: L.tr("settings.section.translation"),
                subtitle: L.tr(
                    model.taskPlan.mediaInputCount == 0 && model.taskPlan.subtitleInputCount > 0
                        ? "workbench.translate.subtitle_subtitle_only"
                        : "workbench.translate.subtitle"
                )
            ) {
                Toggle("", isOn: $model.translationSettings.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(L.tr("translation.enabled"))
            }

            if model.translationSettings.isEnabled {
                enabledContent
            } else {
                Text(L.tr("sidebar.translation.off_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .workbenchCard()
        .disabled(model.isBusy)
    }

    private var enabledContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.taskPlan.showsTranslationTiming {
                LazyVGrid(columns: pairColumns, alignment: .leading, spacing: 12) {
                    targetLanguageField
                    timingField
                }
            } else {
                targetLanguageField
            }

            LazyVGrid(columns: serviceColumns, alignment: .leading, spacing: 12) {
                WorkbenchField(L.tr("translation.engine")) {
                    Picker("", selection: $model.translationSettings.backend) {
                        Text(L.tr("translation.engine.api")).tag(Engine.api)
                        Text(L.tr("translation.engine.ollama")).tag(Engine.ollama)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if model.translationSettings.backend == .api {
                    WorkbenchField(L.tr("translation.provider")) {
                        HStack(spacing: 8) {
                            if model.providers.isEmpty {
                                Text(L.tr("translation.provider.none"))
                                    .font(.caption)
                                    .foregroundStyle(Color(nsColor: .systemOrange))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Picker("", selection: providerSelection) {
                                    ForEach(model.providers) { provider in
                                        Text(provider.name).tag(provider.id)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Button(L.tr("translation.manage_providers")) {
                                openSettings(.providers)
                            }
                            .controlSize(.small)
                        }
                    }
                } else {
                    WorkbenchField(L.tr("translation.ollama_model")) {
                        TextField("qwen2.5", text: $model.translationSettings.ollamaModel)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }

            if model.translationSettings.backend == .api {
                Text(model.translationModelName.isEmpty
                    ? L.tr("translation.model.none")
                    : L.tr("translation.model.value", model.translationModelName))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            if let readinessMessage = translationReadinessMessage {
                Label(readinessMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemOrange))
                    .fixedSize(horizontal: false, vertical: true)
            }

            WorkbenchAdvancedSection(
                title: L.tr("sidebar.more_translation"),
                summary: L.tr("workbench.translate_advanced_note")
            ) {
                advancedControls
            }
        }
    }

    private var targetLanguageField: some View {
        WorkbenchField(L.tr("translation.target_language")) {
            Picker("", selection: $model.translationSettings.targetLanguage) {
                ForEach(Language.allCases, id: \.self) { language in
                    Text(language.displayName).tag(language)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var timingField: some View {
        WorkbenchField(L.tr("translation.timing")) {
            VStack(alignment: .leading, spacing: 4) {
                Picker("", selection: $model.translationSettings.timing) {
                    ForEach(TranslationTiming.allCases) { timing in
                        Text(timing.title).tag(timing)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(model.translationSettings.timing.detail)
                Text(model.translationSettings.timing.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.taskPlan.showsSingleMediaTimingNote {
                    Text(L.tr("translation.timing.single_media_note"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var advancedControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkbenchField(L.tr("translation.output_mode")) {
                Picker("", selection: $model.translationSettings.outputMode) {
                    ForEach(TranslationOutputMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Toggle(L.tr("translation.polish"), isOn: $model.translationSettings.polish)
                .font(.callout)

            Divider()

            WorkbenchField(L.tr("translation.suffix")) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        TextField(
                            L.tr("translation.suffix.placeholder"),
                            text: $model.translationSettings.suffix
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.callout.monospaced())
                        Button(L.tr("translation.suffix.reset")) {
                            model.translationSettings.suffix = TranslationSettings.defaultSuffix
                        }
                        .controlSize(.small)
                    }
                    Text(suffixPreview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(L.tr("translation.suffix.hint"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.translationSettings.suffixNeedsCleanup {
                        Text(L.tr("translation.suffix.cleanup"))
                            .font(.caption2)
                            .foregroundStyle(Color(nsColor: .systemOrange))
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text(L.tr("settings.concurrency"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                stepperRow(
                    title: L.tr("settings.api_workers"),
                    value: $model.translationSettings.apiWorkers,
                    range: 1...64
                )
                stepperRow(
                    title: L.tr("settings.api_retries"),
                    value: $model.translationSettings.apiRetries,
                    range: 0...5
                )
                stepperRow(
                    title: L.tr("settings.ollama_workers"),
                    value: $model.translationSettings.ollamaWorkers,
                    range: 1...64
                )
                stepperRow(
                    title: L.tr("settings.ollama_retries"),
                    value: $model.translationSettings.ollamaRetries,
                    range: 0...5
                )
            }
        }
    }

    private var providerSelection: Binding<String> {
        Binding(
            get: { model.activeProviderID ?? model.providers.first?.id ?? "" },
            set: { model.setActiveProvider(id: $0) }
        )
    }

    private var translationReadinessMessage: String? {
        switch model.translationSettings.backend {
        case .ollama:
            return model.translationModelName.isEmpty ? L.tr("translation.error.missing_model") : nil
        case .api:
            guard let provider = model.activeProvider else {
                return L.tr("translation.error.no_provider")
            }
            if provider.requiresKey, !model.activeProviderHasKey {
                return L.tr("translation.error.missing_key", provider.name)
            }
            if model.translationModelName.isEmpty {
                return L.tr("translation.error.missing_model")
            }
            return nil
        }
    }

    private var suffixPreview: String {
        let language = model.translationSettings.targetLanguage
        let resolved = model.translationSettings.resolvedSuffix(for: language)
        return L.tr("translation.suffix.preview", "movie\(resolved).srt")
    }

    private func stepperRow(
        title: String,
        value: Binding<Int>,
        range: ClosedRange<Int>
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Stepper("", value: value, in: range)
                .labelsHidden()
            Text("\(value.wrappedValue)")
                .font(.system(.caption, design: .monospaced))
                .frame(width: 28, alignment: .trailing)
        }
    }
}

private struct OutputTaskCard: View {
    @EnvironmentObject private var model: AppModel
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WorkbenchCardHeader(
                icon: "folder",
                title: L.tr("sidebar.section.output"),
                subtitle: compact ? "" : L.tr("workbench.output.subtitle")
            ) {
                Text(L.tr("label.file_count", model.expectedOutputFiles.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            if isSubtitleOnlyQueue {
                WorkbenchField(L.tr("label.export_formats")) {
                    Text(model.translationSettings.isEnabled
                        ? L.tr("options.formats.translation_only")
                        : L.tr("workbench.pipeline.subtitles_skipped", model.taskPlan.skippedSubtitleCount))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                WorkbenchField(L.tr("label.export_formats")) {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 88), spacing: 8, alignment: .leading)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(OutputFormat.allCases, id: \.self) { format in
                            formatChip(format)
                        }
                    }
                }

                if !compact {
                    Text(L.tr("options.formats.hint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            WorkbenchField(L.tr("label.output_directory")) {
                HStack(spacing: 8) {
                    Menu {
                        Button(L.tr("options.output.follow")) {
                            model.outputDirectoryPath = ""
                        }
                        if !model.outputDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button(model.outputDirectoryPath) {}
                                .disabled(true)
                        }
                        Divider()
                        Button(L.tr("options.output.choose")) {
                            model.chooseOutputDirectory()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(outputLocationDisplayText(model.outputDirectoryPath))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.primary.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6))
                        )
                    }
                    .menuStyle(.borderlessButton)

                    Button {
                        model.openOutputDirectory()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .controlSize(.small)
                    .help(L.tr("settings.output.open"))
                    .accessibilityLabel(Text(L.tr("settings.output.open")))
                    .disabled(model.inputFiles.isEmpty)
                }
            }

            if !compact {
                Text(L.tr("sidebar.output.auto_srt"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .workbenchCard(padding: compact ? 13 : 16)
        .disabled(model.isBusy)
    }

    private var isSubtitleOnlyQueue: Bool {
        !model.inputFiles.isEmpty && model.taskPlan.mediaInputCount == 0
    }

    private func formatChip(_ format: OutputFormat) -> some View {
        let srtRequired = format == .srt && model.translationSettings.isEnabled
        let effectiveFormats = model.translationSettings.isEnabled
            ? model.outputFormats.union([.srt])
            : model.outputFormats
        let selected = effectiveFormats.contains(format)
        let isLastSelected = selected && effectiveFormats.count == 1 && !srtRequired
        return Button {
            model.setFormat(format, enabled: !selected)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.caption2)
                Text(format.rawValue.uppercased())
                    .font(.system(.caption, design: .monospaced).weight(.medium))
                if srtRequired {
                    Text("· \(L.tr("common.required"))")
                        .font(.caption2)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(selected ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(
                        selected
                            ? Color.accentColor.opacity(0.45)
                            : Color(nsColor: .separatorColor).opacity(0.5)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(model.isBusy || isLastSelected || srtRequired)
        .help(srtRequired
            ? L.tr("options.formats.srt_required")
            : isLastSelected
                ? L.tr("options.formats.hint")
                : L.tr("toggle.export_\(format.rawValue)"))
        .accessibilityLabel(Text(L.tr("toggle.export_\(format.rawValue)")))
        .accessibilityValue(Text(selected ? L.tr("common.on") : L.tr("common.off")))
    }
}

// MARK: - Preview sidebar / strip

struct TaskPreviewSidebar: View {
    @EnvironmentObject private var model: AppModel

    private var outputs: [URL] { model.expectedOutputFiles }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(L.tr("workbench.task_preview"))
                    .font(.system(size: UITypographyScale.scaled(14), weight: .semibold))
                    .padding(.bottom, 14)

                Divider()

                previewInputs
                Divider()
                previewPipeline
                Divider()
                OutputTaskCard(compact: true)
                    .padding(.vertical, 12)
                previewOutputs

                privacyBox
                    .padding(.top, 14)
            }
            .padding(.horizontal, 18)
            .padding(.top, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(width: 288)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L.tr("workbench.task_preview")))
    }

    private var previewInputs: some View {
        VStack(alignment: .leading, spacing: 5) {
            previewLabel(L.tr("workbench.plan.inputs"))
            Text(L.tr("label.file_count", model.inputFiles.count))
                .font(.system(size: UITypographyScale.scaled(20), weight: .semibold))
            Text(L.tr(
                "summary.files_detail",
                model.inputFiles.count,
                model.inputMediaFiles.count,
                model.inputSubtitleFiles.count
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 13)
    }

    private var previewPipeline: some View {
        VStack(alignment: .leading, spacing: 6) {
            previewLabel(L.tr("workbench.plan.pipeline"))
            Text(model.taskPlan.pipelineSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 13)
    }

    private var previewOutputs: some View {
        VStack(alignment: .leading, spacing: 8) {
            previewLabel(L.tr("summary.outputs.title"))
            if outputs.isEmpty {
                Text(L.tr("workbench.no_outputs"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(outputs.prefix(6)), id: \.self) { output in
                    HStack(spacing: 7) {
                        Image(systemName: "doc.text")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(output.lastPathComponent)
                            .font(.system(.caption, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(output.path)
                        Spacer(minLength: 0)
                    }
                }
                if outputs.count > 6 {
                    Text(L.tr("summary.outputs.more", outputs.count - 6))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 13)
    }

    private func previewLabel(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
    }

    private var privacyBox: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(L.tr("settings.privacy_note"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.025))
        )
    }
}

private struct TaskPlanStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            planCell(
                label: L.tr("workbench.plan.inputs"),
                value: L.tr(
                    "summary.files_detail",
                    model.inputFiles.count,
                    model.inputMediaFiles.count,
                    model.inputSubtitleFiles.count
                )
            )
            Divider().frame(height: 30)
            planCell(label: L.tr("workbench.plan.pipeline"), value: model.taskPlan.pipelineSummary)
            Divider().frame(height: 30)
            planCell(
                label: L.tr("workbench.plan.outputs"),
                value: L.tr(
                    "workbench.plan.output_value",
                    model.expectedOutputFiles.count,
                    outputLocationDisplayText(model.outputDirectoryPath)
                )
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.primary.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6))
        )
    }

    private func planCell(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption)
                .foregroundStyle(Color.primary.opacity(0.82))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(value)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Shared workbench pieces

private struct WorkbenchAdvancedSection<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let summary: String
    let content: Content
    @State private var isExpanded = false

    init(
        title: String,
        summary: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.summary = summary
        self.content = content()
    }

    private var isAlwaysVisible: Bool {
        model.advancedOptionsDisplayMode == .alwaysVisible
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if isAlwaysVisible {
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(title)
                    Spacer(minLength: 8)
                } else {
                    Button {
                        isExpanded.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(title)
                            Spacer(minLength: 8)
                            Text(summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.callout)

            if isAlwaysVisible || isExpanded {
                content
                    .padding(.top, 10)
            }
        }
    }
}

private struct WorkbenchCardHeader<Trailing: View>: View {
    let icon: String
    let title: String
    let subtitle: String
    let trailing: Trailing

    init(
        icon: String,
        title: String,
        subtitle: String,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.accentColor.opacity(0.13))
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: UITypographyScale.scaled(15), weight: .semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

private struct WorkbenchField<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            content
        }
    }
}

private extension View {
    func workbenchCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55))
            )
    }
}
