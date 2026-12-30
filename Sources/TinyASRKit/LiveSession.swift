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
    ///     minutes; with it, it stayed cool.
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

    /// Recognises the next piece of audio: 16 kHz, one channel, any length.
    ///
    /// Samples outside -1...1 are limited to it, and ones that are not numbers count as silence.
    public func push(_ samples: [Float]) throws -> [LiveEvent] {
        guard let engine else { throw TinyASRError.alreadyFinished }
        return try engine.push(samples)
    }

    /// Ends the audio and returns the last words. The session cannot be used after this.
    public func finish() throws -> [LiveEvent] {
        guard let engine else { throw TinyASRError.alreadyFinished }
        self.engine = nil
        return try engine.finish()
    }

    /// Owns the engine's session, and keeps the model it reads from alive.
    private final class Engine {
        private let model: SpeechModel
        private let code: String
        private let handle: OpaquePointer
        /// Whether the engine has heard something it has not made final yet.
        private var hasProvisionalWords = false
        /// The audio since the last final words, but no more than five seconds.
        private var recent: [Float] = []

        init(model: SpeechModel, language: String, savesPower: Bool) throws {
            let code = try model.code(for: language)
            let (session, reason) = withEngineError { error, size in
                tinyasr_session_new(
                    model.handle, code, { ProcessInfo.processInfo.systemUptime }, 0, savesPower ? 1 : 0, error, size)
            }
            guard let session else { throw TinyASRError.unexpectedResponse(reason) }
            self.model = model
            self.code = code
            handle = session
        }

        deinit { tinyasr_session_free(handle) }

        func push(_ samples: [Float]) throws -> [LiveEvent] {
            let samples = usableSamples(samples)
            let events = try events(
                samples.withUnsafeBufferPointer { tinyasr_session_push(handle, $0.baseAddress, $0.count) })
            recent += samples
            recent.removeFirst(max(0, recent.count - 5 * 16_000))
            for event in events {
                switch event {
                case .final(let words) where !words.isEmpty: recent = []
                case .provisional(let words): hasProvisionalWords = !words.isEmpty
                default: break
                }
            }
            return events
        }

        /// Some models end silence with a word nobody said, such as "Hvala." in Slovenian. Like a very short word that
        /// was spoken, it appears from nowhere here, so the engine's voice detector decides which of the two it is.
        func finish() throws -> [LiveEvent] {
            let events = try events(tinyasr_session_finish(handle))
            if hasProvisionalWords || events.isEmpty { return events }
            return try RecordedSpeech.words(in: recent, model: model, code: code).isEmpty ? [] : events
        }

        private func events(_ json: UnsafePointer<CChar>?) throws -> [LiveEvent] {
            guard let json else { return [] }
            return try EngineJSON.events(String(cString: json))
        }
    }
}

/// What the engine expects: numbers from -1 to 1. A microphone that changes route can produce others.
func usableSamples(_ samples: [Float]) -> [Float] {
    samples.map { $0.isFinite ? min(max($0, -1), 1) : 0 }
}
