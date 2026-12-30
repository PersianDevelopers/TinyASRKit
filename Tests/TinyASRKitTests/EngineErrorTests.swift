import Testing

@testable import TinyASRKit

@Suite struct EngineErrorTests {
    /// Its own, because the error needs the model's threads, which the other tests keep busy.
    private func model() async throws -> SpeechModel {
        try await SpeechModel.load(
            recognizer: TestData.folder.appending(path: "en-es-it-pt.tzf"), voiceDetector: TestData.voiceDetector,
            threads: 2)
    }

    /// Twice, because the first error must not cost the model its threads.
    @Test func anErrorInTheEngineIsThrownAndTheModelStaysGood() async throws {
        let model = try await model()
        for _ in 1...2 {
            #expect(throws: TinyASRError.engineFailed("tinyasr: a parallel task panicked")) {
                try model.failOnPurpose()
            }
        }
        let session = try model.liveSession(language: "en")
        let events = try await session.push(try Clip.english.samples()) + session.finish()
        let words = events.finalWords
        #expect(words.text == Clip.english.text)
    }

    @Test func aSessionEndsWithTheError() async throws {
        let model = try await model()
        let session = try model.liveSession(language: "en")
        await #expect(throws: TinyASRError.engineFailed("tinyasr: a parallel task panicked")) {
            try await session.withEngine { _ in try model.failOnPurpose() }
        }
        await #expect(throws: TinyASRError.alreadyFinished) { try await session.push([0]) }
        await #expect(throws: TinyASRError.alreadyFinished) { try await session.finish() }
    }
}
