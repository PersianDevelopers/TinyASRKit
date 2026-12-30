import CTinyASR

/// One pass of the engine over recorded audio. Owns the engine's object, and keeps the model it reads from alive.
final class RecordedSpeech {
    /// 1: the simple search. The engine's own choice, 4, silently leaves out whole sentences of recordings in many
    /// languages (tinyasr issue 91).
    private static let beam: UInt32 = 1

    let model: SpeechModel
    let code: String
    private let handle: OpaquePointer

    /// - Parameter code: from `SpeechModel.code(for:)`.
    init(model: SpeechModel, code: String) throws {
        let file = try engineCall { guarded_file_new(model.handle, code, Self.beam, $0, $1) }
        guard let file else { throw TinyASRError.engineFailed("no answer") }
        self.model = model
        self.code = code
        handle = file
    }

    deinit { guarded_file_free(handle) }

    static func words(in samples: [Float], model: SpeechModel, code: String) throws -> [Word] {
        let speech = try RecordedSpeech(model: model, code: code)
        return try speech.push(samples) + speech.finish()
    }

    /// Up to here, in seconds, no more words will come.
    var position: Double { Double(tinyasr_file_position(handle)) }

    /// - Parameter samples: from `usableSamples`.
    func push(_ samples: [Float]) throws -> [Word] {
        try samples.withUnsafeBufferPointer { samples in
            try engineCall { guarded_file_push(handle, samples.baseAddress, samples.count, $0, $1) }
        }
        return try readyWords()
    }

    func finish() throws -> [Word] {
        try engineCall { guarded_file_finish(handle, $0, $1) }
        return try readyWords()
    }

    private func readyWords() throws -> [Word] {
        var words: [Word] = []
        while let json = try engineCall({ guarded_file_next(handle, $0, $1) }) {
            words += try EngineJSON.words(String(cString: json))
        }
        return words
    }
}

/// Recorded speech, with a second look at every long stretch in which the engine heard no words.
///
/// The engine sometimes drops a whole sentence of a recording, and finds it when it hears that stretch alone. Over 36
/// languages this lowered the wrong words from 15.0% to 14.2%, and in Icelandic from 31.9% to 14.6%. Silence costs
/// little: the voice detector passes over it.
final class GapFreeSpeech {
    /// Shorter stretches are usually pauses, where a second look adds words that nobody said.
    private static let longestPause = 4.0
    /// A stretch without words is looked at in parts of about this length, so that memory stays small.
    private static let longestStretch = 30.0

    /// Audio goes to the engine in parts of this many samples. In small ones it can lose the first word after a pause.
    private static let part = 5 * 16_000

    private let speech: RecordedSpeech
    private var waiting: [Float] = []
    /// The audio from `heardUntil` on.
    private var audio: [Float] = []
    private var pushed = 0
    /// Seconds. The words before this are known.
    private var heardUntil = 0.0

    init(_ speech: RecordedSpeech) { self.speech = speech }

    func push(_ samples: [Float]) throws -> [Word] {
        waiting += usableSamples(samples)
        return waiting.count >= Self.part ? try pushWaiting() : []
    }

    private func pushWaiting() throws -> [Word] {
        let samples = waiting
        waiting = []
        audio += samples
        pushed += samples.count
        var words = try complete(speech.push(samples))
        if speech.position - heardUntil > Self.longestStretch { words += try missingWords(until: speech.position) }
        forget()
        return words
    }

    func finish() throws -> [Word] {
        try pushWaiting() + complete(speech.finish()) + missingWords(until: Double(pushed) / 16_000)
    }

    private func complete(_ words: [Word]) throws -> [Word] {
        var all: [Word] = []
        for word in words {
            all += try missingWords(until: word.start)
            all.append(word)
            heardUntil = max(heardUntil, word.end)
        }
        return all
    }

    /// What was said between the last known word and `end`, if that is longer than a pause.
    private func missingWords(until end: Double) throws -> [Word] {
        guard end - heardUntil > Self.longestPause else { return [] }
        let start = heardUntil
        let forgotten = pushed - audio.count
        let last = min(max(0, Int(end * 16_000) - forgotten), audio.count)
        let first = min(max(0, Int(start * 16_000) - forgotten), last)
        heardUntil = end
        return try RecordedSpeech.words(
            in: Array(audio[first..<last]), model: speech.model, code: speech.code
        ).map { $0.moved(by: start) }
    }

    private func forget() {
        let start = pushed - audio.count
        audio.removeFirst(min(max(0, Int(heardUntil * 16_000) - start), audio.count))
    }
}
