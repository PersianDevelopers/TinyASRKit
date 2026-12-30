import AVFoundation
import Testing

@testable import TinyASRKit

@Suite struct FileTranscriberTests {
    @Test(arguments: [Clip.english, .georgian]) func fileTextIsExact(clip: Clip) async throws {
        let model = try await TestData.model(clip.model)
        var words: [Word] = []
        for try await progress in model.transcribe(clip.url, language: clip.name) { words += progress.words }
        #expect(words.text == clip.text)
    }

    @Test func piecesGiveTheSameTextAsAFile() async throws {
        let transcriber = try await TestData.model("en-es-it-pt").fileTranscriber(language: "en")
        var words: [Word] = []
        for piece in try Clip.english.samples().pieces(of: 1_600) { words += try await transcriber.push(piece) }
        words += try await transcriber.finish()
        #expect(words.text == Clip.english.text)
        await #expect(throws: TinyASRError.alreadyFinished) { try await transcriber.push([0]) }
        await #expect(throws: TinyASRError.alreadyFinished) { try await transcriber.finish() }
    }

    /// The engine alone writes 22 of these 52 words: it leaves out the first sentence.
    @Test func sentencesAreNotLeftOut() async throws {
        let model = try await TestData.model("nl-sv-no-da-is-af")
        let whole = Clip.icelandicPair
        var words: [Word] = []
        for try await progress in model.transcribe(whole.url, language: "is") { words += progress.words }
        #expect(words.count >= 50, "\(words.text)")
        // The first sentence ends, and the second begins, where the recording has them.
        #expect(words.count { $0.end <= whole.secondSentence } >= 20)
        #expect(words.count { $0.start >= whole.secondSentence - 0.2 } >= 20)
        #expect(zip(words, words.dropFirst()).allSatisfy { $0.end <= $1.start + 0.1 })
        #expect(try #require(words.last).end <= 26.5)
    }

    @Test func smallPiecesDoNotLoseFirstWords() async throws {
        let transcriber = try await TestData.model("en-es-it-pt").fileTranscriber(language: "en")
        let speech = try Clip.english.samples()
        let pause = [Float](repeating: 0, count: 41_000)
        var words: [Word] = []
        for _ in 0..<12 {
            for piece in (pause + speech).pieces(of: 1_600) { words += try await transcriber.push(piece) }
        }
        words += try await transcriber.finish()
        #expect(words.text == Array(repeating: Clip.english.text, count: 12).joined(separator: " "))
    }

    @Test func aDamagedFileKeepsWhatWasHeard() async throws {
        let file = try await RepeatedClip(times: 6, kind: "caf")
        let whole = try Data(contentsOf: file.url)
        try whole.prefix(whole.count * 45 / 100).write(to: file.url)
        var words: [Word] = []
        await #expect(throws: TinyASRError.self) {
            for try await progress in try await TestData.model("en-es-it-pt").transcribe(file.url, language: "en") {
                words += progress.words
            }
        }
        #expect(words.count { $0.text.hasPrefix("dinosaur") } == 3, "\(words.text)")
    }

    @Test func longPausesAddNothing() async throws {
        let transcriber = try await TestData.model("en-es-it-pt").fileTranscriber(language: "en")
        let pause = [Float](repeating: 0, count: 40 * 16_000)
        let speech = try Clip.english.samples()
        var words: [Word] = []
        for piece in (pause + speech + pause + speech + pause).pieces(of: 16_000) {
            words += try await transcriber.push(piece)
        }
        words += try await transcriber.finish()
        #expect(words.text == Clip.english.text + " " + Clip.english.text)
        #expect(try abs(#require(words.first).start - 40) < 1.5)
    }

    @Test func progressRisesToOne() async throws {
        let file = try await RepeatedClip(times: 6)
        var fractions: [Double] = []
        var words: [Word] = []
        for try await progress in try await TestData.model("en-es-it-pt").transcribe(file.url, language: "en") {
            fractions.append(progress.fraction)
            words += progress.words
        }
        #expect(fractions.count >= 3)
        #expect(zip(fractions, fractions.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(fractions.allSatisfy { (0...1).contains($0) })
        #expect(fractions.last == 1)
        #expect(words.count { $0.text.hasPrefix("dinosaur") } == 6)
        #expect(zip(words, words.dropFirst()).allSatisfy { $0.start <= $1.start })
    }

    /// A partial transcript must not look like a complete one.
    @Test func cancellingThrowsAndStopsTheWork() async throws {
        let file = try await RepeatedClip(times: 140)  // ten minutes
        var model: SpeechModel? = try await loadedForThisTest()
        weak let released = model
        let (started, start) = AsyncStream.makeStream(of: Void.self)
        let reading = Task { [model = try #require(model)] in
            for try await _ in model.transcribe(file.url, language: "en") { start.yield() }
        }
        model = nil
        for await _ in started { break }
        let cancelled = ContinuousClock.now
        reading.cancel()
        await #expect(throws: CancellationError.self) { try await reading.value }
        try await waitUntil { released == nil }
        #expect(released == nil, "the work goes on, or its memory is still held")
        #expect(cancelled.duration(to: .now) < .seconds(2))
    }

    /// Nothing goes on behind the app's back: a second loop starts again from the beginning.
    @Test func leavingTheLoopStopsTheWork() async throws {
        let file = try await RepeatedClip(times: 140)
        let progress = try await TestData.model("en-es-it-pt").transcribe(file.url, language: "en")
        var first: [Double] = []
        for _ in 0..<2 {
            for try await update in progress {
                first.append(update.fraction)
                break
            }
        }
        #expect(first.count == 2)
        #expect(first.first == first.last)
    }

    private func loadedForThisTest() async throws -> SpeechModel {
        try await SpeechModel.load(
            recognizer: TestData.folder.appending(path: "en-es-it-pt.tzf"), voiceDetector: TestData.voiceDetector)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let start = ContinuousClock.now
        while !condition(), start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func aTextFileIsNotAudio() async throws {
        let text = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        try Data("not audio".utf8).write(to: text)
        defer { try? FileManager.default.removeItem(at: text) }
        let model = try await TestData.model("en-es-it-pt")
        let error = await #expect(throws: TinyASRError.self) {
            for try await _ in model.transcribe(text, language: "en") {}
        }
        guard case .unreadableAudio = error else {
            Issue.record("expected .unreadableAudio, got \(String(describing: error))")
            return
        }
        await #expect(throws: TinyASRError.missingFile("gone.wav")) {
            for try await _ in model.transcribe(URL(filePath: "/tmp/gone.wav"), language: "en") {}
        }
        await #expect(throws: TinyASRError.unsupportedLanguage("xx", available: model.languages)) {
            for try await _ in model.transcribe(Clip.english.url, language: "xx") {}
        }
    }

    @Test func anEmptyRecordingHasNoWords() async throws {
        let file = try await RepeatedClip(times: 0)
        let model = try await TestData.model("en-es-it-pt")
        var updates: [FileProgress] = []
        for try await progress in model.transcribe(file.url, language: "en") { updates.append(progress) }
        #expect(updates == [FileProgress(words: [], fraction: 1)])
        #expect(try await model.fileTranscriber(language: "en").finish().isEmpty)
    }
}

/// The English clip several times over, as a file that is removed with this object.
private final class RepeatedClip: Sendable {
    let url: URL

    init(times: Int, kind: String = "wav") async throws {
        url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).\(kind)")
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
            ])
        let samples = try Clip.english.samples() + [Float](repeating: 0, count: 8_000)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        buffer.floatChannelData![0].update(from: samples, count: samples.count)
        for _ in 0..<times { try file.write(from: buffer) }
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}
