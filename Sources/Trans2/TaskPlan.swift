import Foundation
import TransCore

/// What the next (or most recent) batch will actually do.
///
/// The workbench used to infer task copy from `translationSettings.isEnabled`
/// alone. That produced "Start transcription" for SRT-only queues and
/// "bilingual SRT" even when only TXT was selected. This value is the single
/// source of truth for titles, actions, pipeline preview, stage trails and
/// result headings.
enum TaskPlanKind: Equatable, Sendable {
    case transcribeOnly
    case translateOnly
    case transcribeAndTranslate
    case nothing
}

struct TaskPlan: Equatable, Sendable {
    let mediaInputCount: Int
    let subtitleInputCount: Int
    let translation: TranslationSettings
    let outputFormats: Set<OutputFormat>

    init(
        inputs: [URL],
        translation: TranslationSettings,
        outputFormats: Set<OutputFormat>
    ) {
        let subtitles = inputs.filter { $0.pathExtension.lowercased() == "srt" }.count
        self.mediaInputCount = inputs.count - subtitles
        self.subtitleInputCount = subtitles
        self.translation = translation
        self.outputFormats = outputFormats
    }

    var inputCount: Int { mediaInputCount + subtitleInputCount }

    var requiresTranscription: Bool {
        mediaInputCount > 0
    }

    var requiresTranslation: Bool {
        translation.isEnabled && inputCount > 0
    }

    var skippedSubtitleCount: Int {
        translation.isEnabled ? 0 : subtitleInputCount
    }

    var showsTranslationTiming: Bool {
        translation.isEnabled && mediaInputCount > 0
    }

    var showsSingleMediaTimingNote: Bool {
        translation.isEnabled && mediaInputCount == 1
    }

    var effectiveOutputFormats: Set<OutputFormat> {
        translation.isEnabled ? outputFormats.union([.srt]) : outputFormats
    }

    var kind: TaskPlanKind {
        if mediaInputCount > 0 {
            return translation.isEnabled ? .transcribeAndTranslate : .transcribeOnly
        }
        if translation.isEnabled, subtitleInputCount > 0 {
            return .translateOnly
        }
        return .nothing
    }

    var title: String {
        switch kind {
        case .transcribeOnly: return L.tr("workbench.title")
        case .translateOnly: return L.tr("workbench.title.translate_only")
        case .transcribeAndTranslate: return L.tr("workbench.title.transcribe_translate")
        case .nothing: return L.tr("workbench.title.none")
        }
    }

    var startButtonTitle: String {
        switch kind {
        case .transcribeOnly: return L.tr("button.start_transcription")
        case .translateOnly: return L.tr("button.start_translation")
        case .transcribeAndTranslate: return L.tr("button.start_transcribe_translate")
        case .nothing: return L.tr("button.start_processing")
        }
    }

    var pipelineSummary: String {
        switch kind {
        case .nothing:
            if skippedSubtitleCount > 0 {
                return L.tr("workbench.pipeline.subtitles_skipped", skippedSubtitleCount)
            }
            return L.tr("workbench.pipeline.empty")
        case .transcribeOnly, .translateOnly, .transcribeAndTranslate:
            var steps: [String] = []
            if requiresTranscription {
                steps.append(L.tr(
                    subtitleInputCount > 0
                        ? "workbench.pipeline.local_transcription_media"
                        : "workbench.pipeline.local_transcription"
                ))
            }
            if requiresTranslation {
                steps.append(L.tr(
                    "workbench.pipeline.translate_to",
                    translation.targetLanguage.displayName
                ))
                steps.append(L.tr(
                    translation.outputMode == .bilingual
                        ? "workbench.pipeline.bilingual_srt"
                        : "workbench.pipeline.target_only_srt"
                ))
            } else {
                let formats = OutputFormat.allCases
                    .filter { effectiveOutputFormats.contains($0) }
                    .map { $0.rawValue.uppercased() }
                    .joined(separator: " / ")
                if !formats.isEmpty {
                    steps.append(L.tr("workbench.pipeline.source_formats", formats))
                }
            }
            return steps.joined(separator: " → ")
        }
    }

    var readyStatusText: String {
        switch kind {
        case .transcribeOnly:
            if skippedSubtitleCount > 0 {
                return L.tr(
                    "bar.ready_transcribe_skip",
                    mediaInputCount,
                    skippedSubtitleCount
                )
            }
            return L.tr("bar.ready_transcribe", mediaInputCount)
        case .translateOnly:
            return L.tr("bar.ready_translate", subtitleInputCount)
        case .transcribeAndTranslate:
            return L.tr("bar.ready_transcribe_translate", inputCount)
        case .nothing:
            return L.tr("bar.ready_none")
        }
    }
}
