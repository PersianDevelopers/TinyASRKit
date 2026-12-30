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
        private let handle: OpaquePointer
        /// Whether the engine has heard something it has not made final yet.
        private var hasProvisionalWords = false

        init(model: SpeechModel, language: String, savesPower: Bool) throws {
            let code = try model.code(for: language)
            let (session, reason) = withEngineError { error, size in
                tinyasr_session_new(
                    model.handle, code, { ProcessInfo.processInfo.systemUptime }, 0, savesPower ? 1 : 0, error, size)
            }
            guard let session else { throw TinyASRError.unexpectedResponse(reason) }
            self.model = model
            handle = session
        }

        deinit { tinyasr_session_free(handle) }

        func push(_ samples: [Float]) throws -> [LiveEvent] {
            let events = try events(
                usableSamples(samples).withUnsafeBufferPointer {
                    tinyasr_session_push(handle, $0.baseAddress, $0.count)
                })
            for case .provisional(let words) in events { hasProvisionalWords = !words.isEmpty }
            return events
        }

        /// Some models end silence with a word nobody said, such as "Hvala." in Slovenian. Such a word appears from
        /// nowhere here, while a spoken one was provisional first.
        func finish() throws -> [LiveEvent] {
            let events = try events(tinyasr_session_finish(handle))
            return hasProvisionalWords ? events : []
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
