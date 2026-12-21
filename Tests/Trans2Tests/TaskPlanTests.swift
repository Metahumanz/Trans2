import Foundation
import Testing
@testable import Trans2

struct TaskPlanTests {
    private let media = URL(fileURLWithPath: "/tmp/interview.wav")
    private let subtitle = URL(fileURLWithPath: "/tmp/notes.srt")

    @Test
    func mediaOnlyUsesTranscriptionCopy() {
        let plan = TaskPlan(
            inputs: [media],
            translation: TranslationSettings(),
            outputFormats: [.txt, .srt]
        )
        #expect(plan.kind == .transcribeOnly)
        #expect(plan.requiresTranscription)
        #expect(!plan.requiresTranslation)
        #expect(plan.skippedSubtitleCount == 0)
    }

    @Test
    func subtitleOnlyWithTranslationUsesTranslateOnlyCopy() {
        var translation = TranslationSettings()
        translation.isEnabled = true
        let plan = TaskPlan(
            inputs: [subtitle],
            translation: translation,
            outputFormats: [.srt]
        )
        #expect(plan.kind == .translateOnly)
        #expect(!plan.requiresTranscription)
        #expect(plan.requiresTranslation)
        #expect(plan.skippedSubtitleCount == 0)
        #expect(!plan.showsTranslationTiming)
    }

    @Test
    func mixedQueueWithTranslationRunsBothStages() {
        var translation = TranslationSettings()
        translation.isEnabled = true
        let plan = TaskPlan(
            inputs: [media, subtitle],
            translation: translation,
            outputFormats: [.srt]
        )
        #expect(plan.kind == .transcribeAndTranslate)
        #expect(plan.mediaInputCount == 1)
        #expect(plan.subtitleInputCount == 1)
        #expect(plan.inputCount == 2)
        #expect(plan.showsTranslationTiming)
        #expect(plan.showsSingleMediaTimingNote)
    }

    @Test
    func translationOffSkipsSubtitlesInsteadOfClaimingTheyWillBeTranscribed() {
        let plan = TaskPlan(
            inputs: [media, subtitle],
            translation: TranslationSettings(),
            outputFormats: [.txt]
        )
        #expect(plan.kind == .transcribeOnly)
        #expect(plan.skippedSubtitleCount == 1)
        #expect(plan.effectiveOutputFormats == [.txt])
    }

    @Test
    func subtitleOnlyWithoutTranslationHasNothingToDo() {
        let plan = TaskPlan(
            inputs: [subtitle],
            translation: TranslationSettings(),
            outputFormats: [.txt]
        )
        #expect(plan.kind == .nothing)
        #expect(plan.skippedSubtitleCount == 1)
    }

    @Test
    func translationAlwaysKeepsSRTInTheEffectivePlan() {
        var translation = TranslationSettings()
        translation.isEnabled = true
        let plan = TaskPlan(
            inputs: [media],
            translation: translation,
            outputFormats: [.txt]
        )
        #expect(plan.effectiveOutputFormats == [.txt, .srt])
        #expect(plan.showsTranslationTiming)
        #expect(plan.showsSingleMediaTimingNote)
    }
}
