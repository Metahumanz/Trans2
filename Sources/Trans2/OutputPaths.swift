import Foundation
import Darwin

struct PlannedFileOutputs: Sendable {
    let transcriptionPrefix: URL?
    let transcriptionFiles: [URL]
    var translationFile: URL?

    var files: [URL] {
        transcriptionFiles + [translationFile].compactMap { $0 }
    }
}

enum OutputPaths {
    static func temporaryWAVURL(for inputURL: URL) -> URL {
        let stem = inputURL.deletingPathExtension().lastPathComponent
        let name = "\(stem)-\(UUID().uuidString).wav"
        return FileManager.default.temporaryDirectory.appending(path: name)
    }

    static func outputPrefixURL(for inputURL: URL, outputDirectory: URL) -> URL {
        outputDirectory.appending(path: inputURL.deletingPathExtension().lastPathComponent)
    }

    static func uniqueOutputPrefix(
        for inputURL: URL,
        outputDirectory: URL,
        formats: Set<OutputFormat>,
        takenPrefixes: Set<String>,
        reservedPaths: Set<String> = []
    ) -> URL {
        let stem = inputURL.deletingPathExtension().lastPathComponent
        let taken = Set(takenPrefixes.map { pathKey(URL(fileURLWithPath: $0)) })
        var candidate = outputDirectory.appending(path: stem)
        var bump = 0
        while taken.contains(pathKey(candidate)) || outputFiles(prefix: candidate, formats: formats).contains(where: {
            reservedPaths.contains(pathKey($0)) || exists($0)
        }) {
            bump += 1
            candidate = outputDirectory.appending(path: "\(stem)-\(bump)")
        }
        return candidate
    }

    static func plan(
        for inputs: [URL],
        outputDirectory: URL?,
        formats: Set<OutputFormat>,
        translation: TranslationSettings
    ) -> [URL: PlannedFileOutputs] {
        var plan: [URL: PlannedFileOutputs] = [:]
        var reservedPaths = Set(inputs.map(pathKey))
        var takenPrefixes = Set<String>()

        for input in inputs {
            guard input.pathExtension.lowercased() != "srt" else {
                plan[input] = PlannedFileOutputs(transcriptionPrefix: nil, transcriptionFiles: [], translationFile: nil)
                continue
            }
            let directory = outputDirectory ?? input.deletingLastPathComponent()
            let prefix = uniqueOutputPrefix(
                for: input, outputDirectory: directory, formats: formats,
                takenPrefixes: takenPrefixes, reservedPaths: reservedPaths
            )
            let files = outputFiles(prefix: prefix, formats: formats)
            takenPrefixes.insert(pathKey(prefix))
            reservedPaths.formUnion(files.map(pathKey))
            plan[input] = PlannedFileOutputs(transcriptionPrefix: prefix, transcriptionFiles: files, translationFile: nil)
        }

        if translation.isEnabled {
            for input in inputs {
                let source = plan[input]?.transcriptionFiles.first { $0.pathExtension == "srt" } ?? input
                let desired = SRTTranslationService.outputURL(
                    for: source, language: translation.targetLanguage, suffix: translation.suffix,
                    outputDirectory: outputDirectory
                )
                let destination = uniqueFile(desired, reservedPaths: reservedPaths)
                reservedPaths.insert(pathKey(destination))
                plan[input]?.translationFile = destination
            }
        }
        return plan
    }

    static func uniqueFile(_ desired: URL, reservedPaths: Set<String> = []) -> URL {
        let base = desired.deletingPathExtension()
        var candidate = desired
        var bump = 0
        while reservedPaths.contains(pathKey(candidate)) || exists(candidate) {
            bump += 1
            candidate = base.deletingLastPathComponent()
                .appending(path: "\(base.lastPathComponent)-\(bump)")
                .appendingPathExtension(desired.pathExtension)
        }
        return candidate
    }

    static func pathKey(_ url: URL) -> String {
        let url = url.standardizedFileURL
        return url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appending(path: url.lastPathComponent).path.precomposedStringWithCanonicalMapping.lowercased()
    }

    static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Both paths are on the same volume. Publish the complete file without replacing an existing entry.
    static func publish(_ stagedFile: URL, to destination: URL) throws {
        if renamex_np(stagedFile.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return }
        let error = errno
        if error == ENOTSUP {
            try FileManager.default.moveItem(at: stagedFile, to: destination)
            return
        }
        throw NSError(
            domain: NSPOSIXErrorDomain, code: Int(error),
            userInfo: [NSFilePathErrorKey: destination.path]
        )
    }

    static func outputFiles(prefix: URL, formats: Set<OutputFormat>) -> [URL] {
        formats
            .sorted { $0.rawValue < $1.rawValue }
            .map { prefix.appendingPathExtension($0.rawValue) }
    }

    static func outputFiles(for inputURL: URL, outputDirectory: URL, formats: Set<OutputFormat>) -> [URL] {
        outputFiles(prefix: outputPrefixURL(for: inputURL, outputDirectory: outputDirectory), formats: formats)
    }

    static func coreMLModelURL(for modelURL: URL) -> URL {
        let stem = modelURL.deletingPathExtension().lastPathComponent
        return modelURL.deletingLastPathComponent().appending(path: "\(stem)-encoder.mlmodelc")
    }
}
