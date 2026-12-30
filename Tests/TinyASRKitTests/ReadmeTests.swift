import Foundation
import Testing
import TinyASRKit

/// The examples from README.md, compiled and run.
@Suite struct ReadmeTests {
    @Test func theRecordingExampleWorks() async throws {
        let text = try await transcribe(
            Clip.english.url, recognizer: TestData.folder.appending(path: "en-es-it-pt.tzf"),
            voiceDetector: TestData.voiceDetector)
        #expect(text == Clip.english.text)
    }

    @Test func theLiveExampleWorks() async throws {
        let pieces = try Clip.english.samples().pieces(of: 1_600)
        let audio = AsyncStream { continuation in
            for piece in pieces { continuation.yield(piece) }
            continuation.finish()
        }
        try await caption(audio, with: TestData.model("en-es-it-pt"))
    }

    @Test func theReadmeShowsTheseExamples() throws {
        func lines(_ text: Substring) -> [String] {
            text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let source = lines(try String(contentsOf: URL(filePath: #filePath), encoding: .utf8)[...]).joined(
            separator: "\n")
        let readme = try String(
            contentsOf: TestData.folder.deletingLastPathComponent().appending(path: "README.md"), encoding: .utf8)
        let examples = readme.components(separatedBy: "```swift\n").dropFirst().map { $0.prefix { $0 != "`" } }
        #expect(examples.count == 2)
        for example in examples {
            #expect(source.contains(lines(example).joined(separator: "\n")), "differs from the README:\n\(example)")
        }
    }
}

func transcribe(_ recording: URL, recognizer: URL, voiceDetector: URL) async throws -> String {
    let model = try await SpeechModel.load(recognizer: recognizer, voiceDetector: voiceDetector)
    var words: [Word] = []
    for try await progress in model.transcribe(recording, language: "en") {
        words += progress.words
        print("\(Int(progress.fraction * 100))%")
    }
    return words.text
}

func caption(_ audio: AsyncStream<[Float]>, with model: SpeechModel) async throws {
    let session = try model.liveSession(language: "en")
    var final: [Word] = []

    func show(_ events: [LiveEvent]) {
        for event in events {
            switch event {
            case .final(let words): final += words
            case .provisional(let words): print(final.text, words.text)
            case .pause: break
            }
        }
    }

    for await samples in audio {
        show(try await session.push(samples))
    }
    show(try await session.finish())
    print(final.text)
}
