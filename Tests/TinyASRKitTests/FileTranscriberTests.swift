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

    /// The engine's default search loses whole sentences here: it writes about half of them.
    @Test(.enabled(if: LongRecording.isPresent, "needs TestData/long/is.wav, is.txt and nl-sv-no-da-is-af.tzf"))
    func longRecordingsKeepTheirSentences() async throws {
        let expected = try String(contentsOf: LongRecording.text, encoding: .utf8).split(separator: " ").count
        let model = try await TestData.model("nl-sv-no-da-is-af")
        var words: [Word] = []
        for try await progress in model.transcribe(LongRecording.audio, language: "is") { words += progress.words }
        #expect(Double(words.count) >= 0.85 * Double(expected), "\(words.count) of \(expected) words")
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

    @Test func cancellingStopsTheWork() async throws {
        let file = try await RepeatedClip(times: 140)  // ten minutes
        var model: SpeechModel? = try await SpeechModel.load(
            recognizer: TestData.folder.appending(path: "en-es-it-pt.tzf"), voiceDetector: TestData.voiceDetector)
        weak let released = model
        let stream = try #require(model).transcribe(file.url, language: "en")
        model = nil

        let (started, start) = AsyncStream.makeStream(of: Void.self)
        let reading = Task {
            var last = 0.0
            for try await progress in stream {
                last = progress.fraction
                start.yield()
            }
            return last
        }
        for await _ in started { break }
        let cancelled = ContinuousClock.now
        reading.cancel()
        _ = await reading.result
        while released != nil, cancelled.duration(to: .now) < .seconds(5) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(released == nil, "the work goes on, or its memory is still held")
        #expect(cancelled.duration(to: .now) < .seconds(2))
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

/// Twelve Icelandic sentences in one recording, not part of the repository.
private enum LongRecording {
    static let audio = TestData.folder.appending(path: "long/is.wav")
    static let text = TestData.folder.appending(path: "long/is.txt")
    static let isPresent = [audio, text, TestData.folder.appending(path: "nl-sv-no-da-is-af.tzf")]
        .allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
}

/// The English clip several times over, as a file that is removed with this object.
private final class RepeatedClip: Sendable {
    let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")

    init(times: Int) async throws {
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
