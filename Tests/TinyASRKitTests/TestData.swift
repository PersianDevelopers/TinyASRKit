import Foundation

@testable import TinyASRKit

/// The models from `scripts/fetch-test-data.sh`, each loaded once for all tests.
enum TestData {
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "TestData")
    static let voiceDetector = folder.appending(path: "silero_vad.onnx")

    static func model(_ name: String) async throws -> SpeechModel { try await cache.model(name) }

    private static let cache = Cache()

    private actor Cache {
        private var loading: [String: Task<SpeechModel, any Error>] = [:]

        func model(_ name: String) async throws -> SpeechModel {
            let task =
                loading[name]
                ?? Task {
                    try await SpeechModel.load(
                        recognizer: folder.appending(path: "\(name).tzf"), voiceDetector: voiceDetector)
                }
            loading[name] = task
            return try await task.value
        }
    }
}
