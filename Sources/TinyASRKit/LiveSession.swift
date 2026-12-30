import CTinyASR
import Foundation

public enum LiveEvent: Sendable, Equatable {
    /// Words that will not change again. They follow the final words before them.
    case final([Word])
    /// The words after the final ones as they look now. They replace the provisional words before them.
    case provisional([Word])
    /// The speaker paused.
    case pause(at: TimeInterval, sentenceEnded: Bool)
}

extension SpeechModel {
    /// Starts recognising speech as it is spoken.
    ///
    /// - Parameters:
    ///   - language: one of `languages`, in upper or lower case.
    ///   - savesPower: does less work on words that are not final yet. Without it an iPhone 15 overheated after 26
    ///     minutes; with it, it stayed cool. Charging a warm phone overheated it either way.
    public func liveSession(language: String, savesPower: Bool = true) throws -> LiveSession {
        try LiveSession(model: self, language: language, savesPower: savesPower)
    }
}

/// Speech recognised as it is spoken. Push pieces of audio in order, then finish.
///
/// The work runs on the session's own queue, so it holds up neither the caller nor other tasks. If the device cannot
/// keep up, pushed audio waits in memory: watch how far behind you are.
public actor LiveSession {
    private let queue: DispatchSerialQueue
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var engine: Engine?

    init(model: SpeechModel, language: String, savesPower: Bool) throws {
        queue = DispatchSerialQueue(label: "TinyASRKit.LiveSession", qos: .userInitiated)
        engine = try Engine(model: model, language: language, savesPower: savesPower)
    }

    /// How much audio without words the engine keeps in memory.
    var secondsHeld: Double { engine?.secondsHeld ?? 0 }

    /// Recognises the next piece of audio: 16 kHz, one channel, any length.
    /// About 0.1 seconds at a time shows words soonest.
    ///
    /// Samples outside -1...1 are limited to it, and ones that are not numbers count as silence.
    public func push(_ samples: [Float]) throws -> [LiveEvent] {
        try withEngine { try $0.push(samples) }
    }

    /// Ends the audio and returns the last words. The session cannot be used after this.
    public func finish() throws -> [LiveEvent] {
        guard let engine else { throw TinyASRError.alreadyFinished }
        self.engine = nil
        return try engine.finish()
    }

    /// After an error in the engine the session is over.
    func withEngine<Result>(_ work: (Engine) throws -> Result) throws -> Result {
        guard let engine else { throw TinyASRError.alreadyFinished }
        do {
            return try work(engine)
        } catch {
            if case TinyASRError.engineFailed = error { self.engine = nil }
            throw error
        }
    }

    /// Owns the engine's sessions, and keeps the model they read from alive.
    ///
    /// The engine keeps all audio until a sentence ends, so silence would fill the memory: 230 MB an hour. After half a
    /// minute without a word, a new engine session takes over.
    final class Engine {
        private static let piece = 1_600
        private static let longestSilence = 30 * 16_000
        /// Given to the new session too, because a word may just have begun.
        private static let overlap = 2 * 16_000

        private let model: SpeechModel
        private let code: String
        private let savesPower: Bool
        private var handle: OpaquePointer

        private var pushed = 0
        /// Where the audio of the current engine session begins.
        private var sessionStart = 0
        private var lastWord = 0
        /// Whether the engine has heard something it has not made final yet.
        private var hasProvisionalWords = false
        /// The audio since the last final words, but no more than five seconds.
        private var recent: [Float] = []

        var secondsHeld: Double { Double(pushed - max(sessionStart, lastWord)) / 16_000 }

        init(model: SpeechModel, language: String, savesPower: Bool) throws {
            let code = try model.code(for: language)
            handle = try Self.session(model: model, code: code, savesPower: savesPower)
            self.model = model
            self.code = code
            self.savesPower = savesPower
        }

        deinit { guarded_session_free(handle) }

        private static func session(model: SpeechModel, code: String, savesPower: Bool) throws -> OpaquePointer {
            let session = try engineCall { error, size in
                guarded_session_new(
                    model.handle, code, { ProcessInfo.processInfo.systemUptime }, 0, savesPower ? 1 : 0, error, size)
            }
            guard let session else { throw TinyASRError.engineFailed("no answer") }
            return session
        }

        /// In small pieces, so that what is remembered about the last words is exact.
        func push(_ samples: [Float]) throws -> [LiveEvent] {
            let samples = usableSamples(samples)
            var events: [LiveEvent] = []
            for start in stride(from: 0, to: samples.count, by: Self.piece) {
                events += try pushPiece(samples[start..<min(start + Self.piece, samples.count)])
            }
            return events
        }

        private func pushPiece(_ samples: ArraySlice<Float>) throws -> [LiveEvent] {
            pushed += samples.count
            recent += samples
            recent.removeFirst(max(0, recent.count - 5 * 16_000))
            let events = try hear(samples)
            if pushed - lastWord <= Self.longestSilence { return events }
            return try events + startAgain()
        }

        private func hear(_ samples: ArraySlice<Float>) throws -> [LiveEvent] {
            let json = try samples.withUnsafeBufferPointer { samples in
                try engineCall { guarded_session_push(handle, samples.baseAddress, samples.count, $0, $1) }
            }
            let events = try events(json)
            for event in events {
                switch event {
                case .final(let words) where !words.isEmpty:
                    recent = []
                    lastWord = pushed
                case .provisional(let words): hasProvisionalWords = !words.isEmpty
                default: break
                }
            }
            if hasProvisionalWords { lastWord = pushed }
            return events
        }

        private func startAgain() throws -> [LiveEvent] {
            let next = try Self.session(model: model, code: code, savesPower: savesPower)
            guarded_session_free(handle)
            handle = next
            let overlap = recent.suffix(Self.overlap)
            sessionStart = pushed - overlap.count
            lastWord = pushed
            return try hear(overlap)
        }

        /// Some models end silence with a word nobody said, such as "Hvala." in Slovenian. Like a very short word that
        /// was spoken, it appears from nowhere here, so the engine's voice detector decides which of the two it is.
        func finish() throws -> [LiveEvent] {
            let events = try events(engineCall { guarded_session_finish(handle, $0, $1) })
            if hasProvisionalWords || events.isEmpty { return events }
            return try RecordedSpeech.words(in: recent, model: model, code: code).isEmpty ? [] : events
        }

        private func events(_ json: UnsafePointer<CChar>?) throws -> [LiveEvent] {
            guard let json else { return [] }
            let start = Double(sessionStart) / 16_000
            return try EngineJSON.events(String(cString: json)).map { $0.moved(by: start) }
        }
    }
}

extension LiveEvent {
    fileprivate func moved(by seconds: TimeInterval) -> LiveEvent {
        switch self {
        case .final(let words): .final(words.map { $0.moved(by: seconds) })
        case .provisional(let words): .provisional(words.map { $0.moved(by: seconds) })
        case .pause(let at, let sentenceEnded): .pause(at: at + seconds, sentenceEnded: sentenceEnded)
        }
    }
}

/// What the engine expects: numbers from -1 to 1. A microphone that changes route can produce others.
func usableSamples(_ samples: [Float]) -> [Float] {
    samples.map { $0.isFinite ? min(max($0, -1), 1) : 0 }
}
