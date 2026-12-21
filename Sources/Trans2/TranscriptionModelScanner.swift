import Foundation
import TranscribeCpp

enum TranscriptionEngine: String, Codable, Sendable {
    case whisper
    case qwen3ASR
}

struct TranscriptionModelOption: Identifiable, Equatable, Sendable {
    let id: String
    let engine: TranscriptionEngine
    let name: String
    let detail: String
    let path: String
    let variant: String
    let badge: String?
    let sizeBytes: Int64
}

struct QwenModelDownloadOption: Identifiable, Sendable {
    let id: String
    let name: String
    let repository: String
    let fileName: String
    let expectedBytes: Int64
    let expectedDigest: String
    let isRecommended: Bool

    var detail: String {
        "Q5_K_M · \(ByteCountFormatter.string(fromByteCount: expectedBytes, countStyle: .file))"
    }

    static let large = QwenModelDownloadOption(
        id: "qwen-download-1.7b",
        name: "Qwen3-ASR 1.7B",
        repository: "handy-computer/Qwen3-ASR-1.7B-gguf",
        fileName: "Qwen3-ASR-1.7B-Q5_K_M.gguf",
        expectedBytes: 1_517_290_464,
        expectedDigest: "034c557fe92ff8fcd9a9c041cbdaad347be0a86a58d3a348f63cf3f0180879d0",
        isRecommended: true
    )

    static let small = QwenModelDownloadOption(
        id: "qwen-download-0.6b",
        name: "Qwen3-ASR 0.6B",
        repository: "handy-computer/Qwen3-ASR-0.6B-gguf",
        fileName: "Qwen3-ASR-0.6B-Q5_K_M.gguf",
        expectedBytes: 645_356_192,
        expectedDigest: "062a7bcb18675c2fe5ffd0e8b354eac6a1ceada9b2af9ef7168746ae16b54358",
        isRecommended: false
    )

    static let all: [QwenModelDownloadOption] = [large, small]
}

/// Finds Qwen3-ASR GGUF files in the places a local install normally puts
/// them, plus any path the user entered manually. The scanner only reads
/// model metadata; it never initializes a compute session.
enum TranscriptionModelScanner {
    /// Default selection policy: 1.7B first, then the existing Whisper model,
    /// and only then the smaller 0.6B model. An explicit saved selection is
    /// handled by AppModel and wins over this policy.
    static func preferredModelID(in options: [TranscriptionModelOption]) -> String? {
        if let large = options.first(where: {
            $0.engine == .qwen3ASR && $0.variant.lowercased().contains("1.7b")
        }) {
            return large.id
        }
        if let whisper = options.first(where: { $0.engine == .whisper }) {
            return whisper.id
        }
        if let small = options.first(where: {
            $0.engine == .qwen3ASR && $0.variant.lowercased().contains("0.6b")
        }) {
            return small.id
        }
        return options.first?.id
    }

    static func scan(
        whisperModelPath: String,
        manualPaths: [String]
    ) -> [TranscriptionModelOption] {
        var options: [TranscriptionModelOption] = []
        var seen = Set<String>()

        for path in candidateGGUFPaths(manualPaths: manualPaths) {
            guard let option = inspectQwenModel(path: path) else { continue }
            let key = URL(fileURLWithPath: option.path).standardizedFileURL.path
            guard seen.insert(key).inserted else { continue }
            options.append(option)
        }

        if let whisper = whisperOption(path: whisperModelPath) {
            options.append(whisper)
        }

        return options.sorted { lhs, rhs in
            let left = sortRank(lhs)
            let right = sortRank(rhs)
            if left != right { return left < right }
            if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    static func inspectQwenModel(path: String) -> TranscriptionModelOption? {
        let url = URL(fileURLWithPath: PathResolver.expandingTilde(path)).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              url.pathExtension.lowercased() == "gguf"
        else { return nil }

        do {
            let model = try Model(
                path: url.path,
                options: ModelOptions(backend: .cpu, metadataOnly: true)
            )
            guard model.roles.contains(.asr), model.arch.lowercased() == "qwen3_asr" else {
                return nil
            }
            let variant = model.variant
            let lower = variant.lowercased()
            let size = lower.contains("1.7b") ? "1.7B" : (lower.contains("0.6b") ? "0.6B" : "")
            let name = size.isEmpty ? "Qwen3-ASR" : "Qwen3-ASR \(size)"
            let badge: String? = switch size {
            case "1.7B": L.tr("model.badge.recommended")
            case "0.6B": L.tr("model.badge.light")
            default: nil
            }
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            return TranscriptionModelOption(
                id: "qwen:\(url.path)",
                engine: .qwen3ASR,
                name: name,
                detail: L.tr("model.detail.local_gguf", ByteCountFormatter.string(
                    fromByteCount: bytes, countStyle: .file
                )),
                path: url.path,
                variant: variant,
                badge: badge,
                sizeBytes: bytes
            )
        } catch {
            return nil
        }
    }

    private static func whisperOption(path: String) -> TranscriptionModelOption? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let url = URL(fileURLWithPath: PathResolver.expandingTilde(trimmed)).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        return TranscriptionModelOption(
            id: "whisper",
            engine: .whisper,
            name: "Whisper",
            detail: L.tr(
                "model.detail.whisper_local",
                url.lastPathComponent,
                ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            ),
            path: url.path,
            variant: "whisper",
            badge: L.tr("model.badge.existing"),
            sizeBytes: bytes
        )
    }

    private static func sortRank(_ option: TranscriptionModelOption) -> Int {
        guard option.engine == .qwen3ASR else { return 3 }
        let variant = option.variant.lowercased()
        if variant.contains("1.7b") { return 0 }
        if variant.contains("0.6b") { return 1 }
        return 2
    }

    private static func candidateGGUFPaths(manualPaths: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        func append(_ path: String) {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            if seen.insert(url.path).inserted { result.append(url.path) }
        }

        for path in manualPaths {
            append(PathResolver.expandingTilde(path))
        }

        let fileManager = FileManager.default
        for root in searchRoots() {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  let enumerator = fileManager.enumerator(
                      at: root,
                      includingPropertiesForKeys: [.isRegularFileKey],
                      options: [.skipsHiddenFiles, .skipsPackageDescendants]
                  )
            else { continue }

            while let url = enumerator.nextObject() as? URL {
                if enumerator.level > 4 {
                    enumerator.skipDescendants()
                    continue
                }
                guard url.pathExtension.lowercased() == "gguf" else { continue }
                append(url.path)
            }
        }
        return result
    }

    private static func searchRoots() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            PathResolver.applicationSupportRoot.appending(path: "models", directoryHint: .isDirectory),
            PathResolver.legacyApplicationSupportRoot.appending(path: "runtime/Models", directoryHint: .isDirectory),
            PathResolver.legacyApplicationSupportRoot.appending(path: "custom-runtime", directoryHint: .isDirectory),
            home.appending(path: "Library/Application Support/com.henjicc.sayit/models", directoryHint: .isDirectory),
            home.appending(path: "Downloads", directoryHint: .isDirectory),
            home.appending(path: "Documents", directoryHint: .isDirectory),
            home.appending(path: "Desktop", directoryHint: .isDirectory),
            PathResolver.projectRoot.appending(path: "Models", directoryHint: .isDirectory),
        ]
    }
}
