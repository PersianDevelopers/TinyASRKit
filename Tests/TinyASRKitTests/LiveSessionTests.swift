import Foundation
import Testing

@testable import TinyASRKit

@Suite struct LiveSessionTests {
    @Test(arguments: [Clip.english, .georgian]) func liveTextIsExact(clip: Clip) async throws {
        let samples = try clip.samples()
        let words = try await finalWords(samples, in: try await session(for: clip))
        #expect(words.text == clip.text)
        #expect(zip(words, words.dropFirst()).allSatisfy { $0.start <= $1.start })
        let length = Double(samples.count) / 16_000
        #expect(words.allSatisfy { $0.start >= 0 && $0.start <= $0.end && $0.end <= length + 0.5 })
    }

    @Test func wordsAppearBeforeTheyAreFinal() async throws {
        let session = try await session(for: .english)
        var sawProvisional = false
        for piece in try Clip.english.samples().pieces(of: 1_600) {
            for case .provisional(let words) in try await session.push(piece) where !words.isEmpty {
                sawProvisional = true
            }
        }
        #expect(sawProvisional)
    }

    @Test func pieceSizeDoesNotLoseWords() async throws {
        let words = try await finalWords(
            try Clip.english.samples(), pieces: 97, in: try await session(for: .english))
        #expect(words.text == Clip.english.text)
    }

    @Test func silenceAndNothingGiveNoWords() async throws {
        let session = try await session(for: .english)
        #expect(try await session.push([]).finalWords.isEmpty)
        #expect(try await finalWords([Float](repeating: 0, count: 5 * 16_000), in: session).isEmpty)
    }

    /// The engine alone ends this silence with "Hvala.", "Thank you."
    @Test func silenceDoesNotInventAWord() async throws {
        let session = try await TestData.model("bg-sr-hr-bs-sl-mk").liveSession(language: "sl")
        #expect(try await finalWords([Float](repeating: 0, count: 3 * 16_000), in: session).isEmpty)
    }

    /// Half a second of the Georgian clip: "pyramid", over before the engine has shown any words.
    @Test func aShortWordRightBeforeTheEndIsKept() async throws {
        let word = Array(try Clip.georgian.samples()[27_200..<35_200])
        #expect(try await finalWords(word, in: try await session(for: .georgian)).text == "Პირამიდა")
    }

    /// A pause and 0.3 s of speech right before the end, which the engine first shows at the end.
    @Test(arguments: [24_000, 40_000, 80_000]) func largePiecesKeepTheLastWords(from start: Int) async throws {
        let speech = try Clip.georgian.samples()
        let audio = speech + [Float](repeating: 0, count: 16_000) + speech[start..<start + 4_800]
        let small = try await finalWords(audio, in: try await session(for: .georgian))
        let whole = try await finalWords(audio, pieces: audio.count, in: try await session(for: .georgian))
        #expect(small.count > 9)
        #expect(whole.text == small.text)
    }

    /// The engine alone keeps every second of silence, 230 MB an hour.
    @Test func longSilenceTakesNoMemoryAndLosesNoSpeech() async throws {
        let speech = try Clip.english.samples()
        let session = try await session(for: .english)
        var words: [Word] = []
        var pushed = 0
        var starts: [Double] = []
        // Speech begins at a different moment each time, also around where the silence is let go.
        for silence in [20.0, 29.6, 29.9, 30.0, 30.1, 30.4, 95.0] {
            let audio = [Float](repeating: 0, count: Int(silence * 16_000)) + speech
            starts.append(Double(pushed) / 16_000 + silence)
            for piece in audio.pieces(of: 1_600) {
                words += try await session.push(piece).finalWords
                #expect(await session.secondsHeld <= 30)
            }
            pushed += audio.count
        }
        words += try await session.finish().finalWords
        #expect(words.text == Array(repeating: Clip.english.text, count: 7).joined(separator: " "))
        let firsts = words.filter { $0.text == "Many" }.map(\.start)
        #expect(firsts.count == 7)
        #expect(zip(firsts, starts).allSatisfy { abs($0 - $1) < 1.5 }, "\(firsts) \(starts)")
    }

    @Test func loudSamplesAreLimited() {
        #expect(usableSamples([2, -3, 0.5, .nan, .infinity]) == [1, -1, 0.5, 0, 0])
    }

    @Test func silenceAfterSpeechDoesNotInventAWord() async throws {
        let session = try await TestData.model("bg-sr-hr-bs-sl-mk").liveSession(language: "sl")
        for piece in (try Clip.english.samples() + [Float](repeating: 0, count: 8 * 16_000)).pieces(of: 1_600) {
            _ = try await session.push(piece)
        }
        #expect(try await session.finish().finalWords.isEmpty)
    }

    @Test func brokenSamplesAreTreatedAsSilence() async throws {
        let broken: [Float] = [.nan, .infinity, -.infinity]
        let second = (0..<16_000).map { broken[$0 % 3] }
        let words = try await finalWords(
            second + (try Clip.english.samples()), in: try await session(for: .english))
        #expect(words.text == Clip.english.text)
    }

    @Test func aFinishedSessionRefusesMore() async throws {
        let session = try await session(for: .english)
        _ = try await session.finish()
        await #expect(throws: TinyASRError.alreadyFinished) { try await session.push([0]) }
        await #expect(throws: TinyASRError.alreadyFinished) { try await session.finish() }
    }

    @Test func aSessionOutlivesItsModel() async throws {
        var model: SpeechModel? = try await SpeechModel.load(
            recognizer: TestData.folder.appending(path: "en-es-it-pt.tzf"), voiceDetector: TestData.voiceDetector)
        weak let released = model
        var session: LiveSession? = try model?.liveSession(language: "en")
        model = nil
        #expect(try await finalWords(try Clip.english.samples(), in: try #require(session)).text == Clip.english.text)
        session = nil
        #expect(released == nil, "nothing uses the model any more, so its memory must be free")
    }

    @Test func twoSessionsShareAModel() async throws {
        let samples = try Clip.english.samples()
        let (one, two) = (try await session(for: .english), try await session(for: .english))
        async let first = finalWords(samples, in: one)
        async let second = finalWords(samples, in: two)
        #expect(try await first.text == Clip.english.text)
        #expect(try await second.text == Clip.english.text)
    }

    @Test(arguments: ["", "xx", "en,es"]) func vagueLanguagesAreRefused(language: String) async throws {
        let model = try await TestData.model("en-es-it-pt")
        #expect(throws: TinyASRError.unsupportedLanguage(language, available: model.languages)) {
            try model.liveSession(language: language)
        }
    }

    @Test func languagesIgnoreCase() async throws {
        _ = try await TestData.model("en-es-it-pt").liveSession(language: "EN")
    }

    private func session(for clip: Clip) async throws -> LiveSession {
        try await TestData.model(clip.model).liveSession(language: clip.name)
    }

    private func finalWords(_ samples: [Float], pieces: Int = 1_600, in session: LiveSession) async throws -> [Word] {
        var words: [Word] = []
        for piece in samples.pieces(of: pieces) { words += try await session.push(piece).finalWords }
        return try await words + session.finish().finalWords
    }
}

extension [LiveEvent] {
    var finalWords: [Word] {
        flatMap { event -> [Word] in
            guard case .final(let words) = event else { return [] }
            return words
        }
    }
}
