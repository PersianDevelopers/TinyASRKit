import Foundation
import Testing

@testable import TinyASRKit

/// Every model in a folder loads and runs. Takes minutes, so it runs only when asked:
///
///     TINYASR_MODELS=/path/to/models swift test -c release --filter EveryModel
@Suite(.serialized) struct EveryModelTests {
    static let folder = ProcessInfo.processInfo.environment["TINYASR_MODELS"].map { URL(filePath: $0) }

    @Test(.enabled(if: folder != nil, "needs TINYASR_MODELS, a folder of .tzf files and silero_vad.onnx"))
    func everyModelRunsInEveryLanguage() async throws {
        let folder = try #require(Self.folder)
        let models = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "tzf" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try #require(!models.isEmpty, "no models in the folder")

        // The clip is foreign to most of them, so only that they run counts, not the text.
        let samples = try Clip.english.samples()
        for file in models {
            let model = try await SpeechModel.load(
                recognizer: file, voiceDetector: folder.appending(path: "silero_vad.onnx"))
            #expect(!model.languages.isEmpty, "\(file.lastPathComponent)")
            for language in model.languages {
                let live = try model.liveSession(language: language)
                for piece in samples.pieces(of: 1_600) { _ = try await live.push(piece) }
                _ = try await live.finish()
                let recorded = try model.fileTranscriber(language: language)
                _ = try await recorded.push(samples)
                _ = try await recorded.finish()
            }
            print("\(file.lastPathComponent): \(model.languages.joined(separator: " "))")
        }
        print("\(models.count) models")
    }
}
