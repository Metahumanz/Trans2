import SwiftUI
import TransCore

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case providers
    case runtime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L.tr("settings.tab.general")
        case .providers: return L.tr("settings.tab.translation_services")
        case .runtime: return L.tr("settings.tab.runtime")
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .providers: return "server.rack"
        case .runtime: return "cpu"
        }
    }
}

/// App-level settings only: language/updates, model/runtime paths, and
/// translation service credentials. Task-level transcription, translation,
/// and output controls live in the main workbench.
struct SettingsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var tab: SettingsTab

    init(initialTab: SettingsTab = .general) {
        var resolved = initialTab
        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["TRANS2_DEBUG_SETTINGS_TAB"],
           let debugTab = SettingsTab(rawValue: raw) {
            resolved = debugTab
        }
        #endif
        _tab = State(initialValue: resolved)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L.tr("settings.title"))
                    .font(.system(size: 20, weight: .semibold))
                Spacer()
                Button(L.tr("button.done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            TabView(selection: $tab) {
                GeneralSettingsTab()
                    .tabItem { Label(SettingsTab.general.title, systemImage: SettingsTab.general.systemImage) }
                    .tag(SettingsTab.general)

                TranslationProviderManager()
                    .padding(16)
                    .tabItem { Label(SettingsTab.providers.title, systemImage: SettingsTab.providers.systemImage) }
                    .tag(SettingsTab.providers)

                RuntimeSettingsTab()
                    .tabItem { Label(SettingsTab.runtime.title, systemImage: SettingsTab.runtime.systemImage) }
                    .tag(SettingsTab.runtime)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .frame(width: 820, height: 660)
    }
}

private struct SettingsPane<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                content
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct GeneralSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsPane {
            GroupBox(L.tr("settings.section.general")) {
                LabeledRow(title: L.tr("label.interface_language")) {
                    Picker(L.tr("label.interface_language"), selection: $model.appLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 200, alignment: .leading)
                }
                .padding(.vertical, 4)
            }

            GroupBox(L.tr("settings.workbench.section")) {
                LabeledRow(title: L.tr("advanced.display.mode_label")) {
                    Picker(L.tr("advanced.display.mode_label"), selection: $model.advancedOptionsDisplayMode) {
                        ForEach(AdvancedOptionsDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 200, alignment: .leading)
                }
                .padding(.vertical, 4)
            }

            GroupBox(L.tr("settings.updates")) {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledRow(title: L.tr("settings.current_version")) {
                        Text("v\(model.appVersion)")
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Toggle(L.tr("settings.auto_check_updates"), isOn: $model.autoCheckUpdates)

                    HStack(spacing: 10) {
                        Button(L.tr("settings.check_updates")) {
                            model.checkForUpdates()
                        }
                        .disabled(model.isCheckingForUpdates)

                        if model.isCheckingForUpdates {
                            ProgressView().controlSize(.small)
                        }
                        Text(model.updateStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    if let info = model.updateInfo {
                        Divider()
                        Text(L.tr("settings.update_available", info.version))
                            .font(.headline)
                        if !info.notes.isEmpty {
                            ScrollView {
                                Text(plainNotes(info.notes))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(maxHeight: 150)
                        }
                        HStack(spacing: 10) {
                            Button(L.tr("settings.download_update")) {
                                model.downloadUpdate()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.isDownloadingUpdate)

                            Button(L.tr("settings.open_release_page")) {
                                model.openUpdatePage()
                            }
                            .buttonStyle(.bordered)

                            if model.isDownloadingUpdate {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }

                    if model.downloadedUpdate != nil {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color(nsColor: .systemGreen))
                            Text(model.updateStatusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            Spacer()
                            Button(L.tr("settings.show_download")) {
                                model.revealDownloadedUpdate()
                            }
                            .font(.caption)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Text(L.tr("settings.privacy_note"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// SwiftUI's Text only understands inline Markdown; keep the generated
    /// release notes readable by dropping block markers but preserving lines.
    private func plainNotes(_ notes: String) -> String {
        notes.components(separatedBy: .newlines).map { raw in
            var line = raw
            line = line.replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^---+$"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: "**", with: "")
            line = line.replacingOccurrences(of: "`", with: "")
            line = line.replacingOccurrences(of: #"^_(.+)_$"#, with: "$1", options: .regularExpression)
            line = line.replacingOccurrences(
                of: #"\[([^\]]+)\]\([^)]+\)"#,
                with: "$1",
                options: .regularExpression
            )
            return line
        }
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct RuntimeSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    private var qwenModels: [TranscriptionModelOption] {
        model.availableTranscriptionModels.filter { $0.engine == .qwen3ASR }
    }

    var body: some View {
        SettingsPane {
            GroupBox(L.tr("settings.section.paths")) {
                VStack(spacing: 12) {
                    pathRow(title: L.tr("field.whisper_cli"), text: $model.whisperCLIPath) {
                        model.chooseWhisperCLI()
                    }
                    pathRow(title: L.tr("field.model_file"), text: $model.modelPath) {
                        model.chooseModel()
                    }
                    vadModelPathRow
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
                        Spacer()
                        if model.isDownloadingVADModel {
                            Button(L.tr("button.cancel_download"), role: .destructive) {
                                model.cancelVADModelDownload()
                            }
                        } else if !model.hasResolvableVADModel {
                            Button(L.tr("vad.download")) { model.downloadVADModel() }
                                .disabled(!model.canDownloadRuntimeAssets)
                        }
                    }
                    if model.isDownloadingVADModel {
                        HStack(spacing: 12) {
                            if let progress = model.downloadProgress {
                                ProgressView(value: progress).frame(width: 200)
                            } else {
                                ProgressView().controlSize(.small)
                            }
                            Text(model.statusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            GroupBox(L.tr("settings.qwen_models")) {
                VStack(alignment: .leading, spacing: 10) {
                    if qwenModels.isEmpty {
                        Text(L.tr("model.scan.none"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(qwenModels) { option in
                            HStack(alignment: .center, spacing: 8) {
                                Image(systemName: option.id == model.selectedTranscriptionModelID
                                    ? "checkmark.circle.fill"
                                    : "circle")
                                    .foregroundStyle(option.id == model.selectedTranscriptionModelID
                                        ? Color.accentColor
                                        : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.name)
                                    Text(URL(fileURLWithPath: option.path).lastPathComponent)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .help(option.path)
                                }
                                Spacer(minLength: 8)
                                if let badge = option.badge {
                                    Text(badge)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    HStack {
                        Button(L.tr("workbench.model_selector.scan")) {
                            model.scanLocalTranscriptionModels()
                        }
                        .controlSize(.small)
                        Spacer()
                    }

                    Text(L.tr("settings.qwen_models.note"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }

            GroupBox(L.tr("hf.section")) {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledRow(title: L.tr("hf.source.label")) {
                        Picker(L.tr("hf.source.label"), selection: $model.huggingFaceDownloadSource) {
                            ForEach(HuggingFaceDownloadSource.allCases) { source in
                                Text(source.displayName).tag(source)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(width: 230, alignment: .leading)
                        .disabled(model.isBusy)
                    }
                    if model.huggingFaceDownloadSource == .custom {
                        LabeledRow(title: L.tr("hf.endpoint.custom")) {
                            TextField("https://example.com", text: $model.customHuggingFaceEndpoint)
                                .textFieldStyle(.roundedBorder)
                                .disabled(model.isBusy)
                        }
                    }
                    LabeledRow(title: L.tr("hf.endpoint.current")) {
                        Text(model.huggingFaceEndpointDisplayText)
                            .font(.callout.monospaced())
                            .foregroundStyle(model.isHuggingFaceEndpointInvalid
                                ? Color(nsColor: .systemOrange)
                                : .secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if model.isHuggingFaceEndpointInvalid {
                        Text(L.tr("hf.endpoint.invalid_detail"))
                            .font(.caption)
                            .foregroundStyle(Color(nsColor: .systemOrange))
                    }
                    if model.hasHuggingFaceEnvironmentOverride {
                        Text(L.tr("hf.endpoint.environment_override", HuggingFaceEndpoint.environmentVariableName))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    downloadStatusRow
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var vadModelPathRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledRow(title: L.tr("vad.model_path")) {
                HStack(spacing: 8) {
                    TextField(L.tr("vad.model_path_unavailable"), text: .constant(model.vadModelDisplayPath))
                        .textFieldStyle(.roundedBorder)
                        .disabled(true)
                        .textSelection(.enabled)
                    Button(L.tr("button.choose")) { model.chooseVADModel() }
                        .disabled(model.isBusy)
                }
            }
            HStack(spacing: 8) {
                Text(model.isVADModelUsingAutomaticPath ? L.tr("vad.path_automatic") : L.tr("vad.path_manual"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !model.vadSettings.modelPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(L.tr("vad.restore_automatic")) { model.restoreAutomaticVADModel() }
                        .buttonStyle(.link)
                        .font(.caption)
                        .disabled(model.isBusy)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var downloadStatusRow: some View {
        if model.isDownloadingRuntime {
            HStack(spacing: 12) {
                if let progress = model.downloadProgress {
                    ProgressView(value: progress)
                        .frame(width: 200)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(model.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Button(L.tr("button.cancel_download"), role: .destructive) {
                    model.cancelRuntimeDownload()
                }
            }
        } else if !model.downloadableRuntimeComponents.isEmpty {
            HStack(spacing: 12) {
                Button(L.tr("button.download_runtime")) {
                    model.startRuntimeDownload()
                }
                .disabled(!model.canDownloadRuntimeAssets)
                Text(L.tr("privacy.download"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func pathRow(title: String, text: Binding<String>, choose: @escaping () -> Void) -> some View {
        LabeledRow(title: title) {
            HStack(spacing: 8) {
                TextField("", text: text)
                    .textFieldStyle(.roundedBorder)
                Button(L.tr("button.choose"), action: choose)
                    .disabled(model.isBusy)
            }
        }
    }
}
