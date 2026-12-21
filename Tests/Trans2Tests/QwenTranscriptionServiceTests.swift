import Foundation
import Testing
@testable import Trans2

struct QwenTranscriptionServiceTests {

    @Test
    func cueRangesMergeShortPausesAndPadWithoutOverlap() {
        let ranges = QwenTranscriptionService.cueRanges(
            speechRanges: [
                (start: 0, end: 1_000),
                (start: 1_300, end: 2_500),
                (start: 5_000, end: 6_000),
            ],
            totalSamples: 20_000,
            sampleRate: 1_000
        )
        #expect(ranges == [0..<2_600, 4_900..<6_100])
    }

    @Test
    func cueRangesStartANewCueWhenTheGapIsTooLong() {
        let ranges = QwenTranscriptionService.cueRanges(
            speechRanges: [
                (start: 0, end: 900),
                (start: 950, end: 1_800),
                (start: 2_700, end: 3_500),
            ],
            totalSamples: 5_000,
            sampleRate: 1_000
        )
        #expect(ranges == [0..<1_900, 2_600..<3_600])
    }

    @Test
    func cueRangesHonorVADPaddingAndSilenceSettings() {
        let ranges = QwenTranscriptionService.cueRanges(
            speechRanges: [
                (start: 0, end: 1_000),
                (start: 1_500, end: 2_000),
            ],
            totalSamples: 4_000,
            sampleRate: 1_000,
            paddingMs: 0,
            maxGapMs: 300
        )
        #expect(ranges == [0..<1_000, 1_500..<2_000])

        let merged = QwenTranscriptionService.cueRanges(
            speechRanges: [
                (start: 0, end: 1_000),
                (start: 1_500, end: 2_000),
            ],
            totalSamples: 4_000,
            sampleRate: 1_000,
            paddingMs: 0,
            maxGapMs: 700
        )
        #expect(merged == [0..<2_000])
    }

    @Test
    func qwenVADOptionsComeFromTheTaskSettings() {
        var settings = VADSettings.default
        settings.threshold = 0.65
        settings.minSpeechDurationMs = 400
        settings.minSilenceDurationMs = 800
        settings.speechPadMs = 150

        let options = QwenTranscriptionService.vadOptions(from: settings)
        #expect(options.threshold == 0.65)
        #expect(options.minSpeechMs == 400)
        #expect(options.minSilenceMs == 800)
        // Padding is applied once in cueRanges so the slider has an exact
        // effect on subtitle boundaries.
        #expect(options.speechPadMs == 0)
    }

    @Test
    func writeProducesValidSRTAndVTT() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "trans2-qwen-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let cues = [
            QwenTranscriptionService.Cue(start: 0, end: 1.234, text: "你好"),
            QwenTranscriptionService.Cue(start: 61.5, end: 62, text: "世界"),
        ]
        let srtURL = directory.appending(path: "out.srt")
        try QwenTranscriptionService.write(cues: cues, language: "zh", format: "srt", to: srtURL)
        let srt = try String(contentsOf: srtURL, encoding: .utf8)
        #expect(srt.contains("00:00:00,000 --> 00:00:01,234\n你好"))
        #expect(srt.contains("00:01:01,500 --> 00:01:02,000\n世界"))

        let vttURL = directory.appending(path: "out.vtt")
        try QwenTranscriptionService.write(cues: cues, language: "zh", format: "vtt", to: vttURL)
        let vtt = try String(contentsOf: vttURL, encoding: .utf8)
        #expect(vtt.hasPrefix("WEBVTT\n\n"))
        #expect(vtt.contains("00:01:01.500 --> 00:01:02.000"))
    }

    @Test
    func writeProducesWhisperCompatibleTranscriptJSON() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "trans2-qwen-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let cues = [QwenTranscriptionService.Cue(start: 0, end: 1, text: "你好")]
        try QwenTranscriptionService.write(cues: cues, language: "zh", format: "json", to: url)
        let data = try Data(contentsOf: url)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let transcription = try #require(root["transcription"] as? [[String: Any]])
        #expect(transcription.count == 1)
        #expect(transcription.first?["text"] as? String == "你好")
        #expect(root["language"] as? String == "zh")
    }

    @Test
    func defaultSelectionPrefersLargeQwenThenWhisperThenSmallQwen() {
        let small = TranscriptionModelOption(
            id: "qwen:small", engine: .qwen3ASR, name: "Qwen3-ASR 0.6B",
            detail: "", path: "/tmp/small.gguf", variant: "qwen3-asr-0.6b",
            badge: nil, sizeBytes: 0
        )
        let large = TranscriptionModelOption(
            id: "qwen:large", engine: .qwen3ASR, name: "Qwen3-ASR 1.7B",
            detail: "", path: "/tmp/large.gguf", variant: "qwen3-asr-1.7b",
            badge: nil, sizeBytes: 0
        )
        let whisper = TranscriptionModelOption(
            id: "whisper", engine: .whisper, name: "Whisper",
            detail: "", path: "/tmp/whisper.bin", variant: "whisper",
            badge: nil, sizeBytes: 0
        )

        #expect(TranscriptionModelScanner.preferredModelID(in: [small, whisper, large]) == large.id)
        #expect(TranscriptionModelScanner.preferredModelID(in: [small, whisper]) == whisper.id)
        #expect(TranscriptionModelScanner.preferredModelID(in: [small]) == small.id)
    }
}
