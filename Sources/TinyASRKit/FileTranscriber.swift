import AVFoundation
import CTinyASR

public struct FileProgress: Sendable, Equatable {
    /// The words since the last update. They do not change again.
    public let words: [Word]
    /// How much of the file has been read, from 0 to 1.
    public let fraction: Double
}

extension SpeechModel {
    /// Starts recognising recorded speech that you read yourself. For a file, use `transcribe(_:language:)`.
    public func fileTranscriber(language: String) throws -> FileTranscriber {
        try FileTranscriber(model: self, language: language)
    }

    /// Recognises an audio file, in any format `AVAudioFile` can read. A long file is read a piece at a time.
    ///
    /// The work starts with the loop that reads the updates, and stops when that loop is left. If the task is cancelled,
    /// the loop throws `CancellationError`. If the file turns out to be damaged, the loop throws after the last words
    /// that could be heard.
    public func transcribe(_ file: URL, language: String) -> FileTranscription {
        FileTranscription(model: self, file: file, language: language)
    }
}

/// The updates of `SpeechModel.transcribe(_:language:)`. Every loop over it transcribes the file from the beginning.
public struct FileTranscription: AsyncSequence, Sendable {
    public typealias Element = FileProgress

    let model: SpeechModel
    let file: URL
    let language: String

    public struct AsyncIterator: AsyncIteratorProtocol {
        var updates: AsyncThrowingStream<FileProgress, any Error>.Iterator

        public mutating func next() async throws -> FileProgress? {
            if let update = try await updates.next() { return update }
            // The stream just ends when its task is cancelled, which would look like a complete transcript.
            try Task.checkCancellation()
            return nil
        }
    }

    public func makeAsyncIterator() -> AsyncIterator {
        let (updates, continuation) = AsyncThrowingStream.makeStream(of: FileProgress.self)
        let work = Task(priority: .userInitiated) { [self] in
            do {
                try await run(continuation)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in work.cancel() }
        return AsyncIterator(updates: updates.makeAsyncIterator())
    }

    private func run(_ updates: AsyncThrowingStream<FileProgress, any Error>.Continuation) async throws {
        let transcriber = try model.fileTranscriber(language: language)
        var audio = try AudioFileReader(file)
        var fraction = 0.0
        while true {
            try Task.checkCancellation()
            let piece: AudioFileReader.Piece
            do {
                guard let next = try audio.next() else { return }
                piece = next
            } catch {
                updates.yield(FileProgress(words: try await transcriber.finish(), fraction: fraction))
                throw error
            }
            var words = try await transcriber.push(piece.samples)
            if piece.isLast { words += try await transcriber.finish() }
            fraction = piece.fraction
            updates.yield(FileProgress(words: words, fraction: fraction))
        }
    }
}

/// Recorded speech. Push the audio in order, then finish.
///
/// Faster than `LiveSession` and lighter on the battery, but words come a sentence at a time.
public actor FileTranscriber {
    private let queue: DispatchSerialQueue
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var speech: GapFreeSpeech?

    init(model: SpeechModel, language: String) throws {
        queue = DispatchSerialQueue(label: "TinyASRKit.FileTranscriber", qos: .userInitiated)
        speech = GapFreeSpeech(try RecordedSpeech(model: model, code: model.code(for: language)))
    }

    /// Adds the next piece of audio, 16 kHz, one channel, any length, and returns the sentences that are complete.
    ///
    /// Samples outside -1...1 are limited to it, and ones that are not numbers count as silence.
    public func push(_ samples: [Float]) throws -> [Word] {
        guard let speech else { throw TinyASRError.alreadyFinished }
        do {
            return try speech.push(samples)
        } catch {
            if case TinyASRError.engineFailed = error { self.speech = nil }
            throw error
        }
    }

    /// Ends the audio and returns the last words. The transcriber cannot be used after this.
    public func finish() throws -> [Word] {
        guard let speech else { throw TinyASRError.alreadyFinished }
        self.speech = nil
        return try speech.finish()
    }
}

/// Reads an audio file as 16 kHz mono, five seconds at a time.
private struct AudioFileReader {
    struct Piece {
        let samples: [Float]
        let fraction: Double
        let isLast: Bool
    }

    private let file: AVAudioFile
    private let converter: SampleConverter
    private let buffer: AVAudioPCMBuffer
    private var isDone = false

    init(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            throw TinyASRError.missingFile(url.lastPathComponent)
        }
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw TinyASRError.unreadableAudio("“\(url.lastPathComponent)” is not an audio file this device can open")
        }
        let format = file.processingFormat
        converter = try SampleConverter(from: format)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 5))
        else { throw TinyASRError.unreadableAudio("not enough memory") }
        self.buffer = buffer
    }

    /// `nil` after the last piece. Even an empty file has one piece.
    mutating func next() throws -> Piece? {
        if isDone { return nil }
        buffer.frameLength = 0
        if file.framePosition < file.length {
            do {
                try file.read(into: buffer)
            } catch {
                throw TinyASRError.unreadableAudio("the file is damaged after \(seconds) seconds")
            }
        }
        isDone = file.framePosition >= file.length || buffer.frameLength == 0
        var samples = buffer.frameLength > 0 ? try converter.convert(buffer) : []
        if isDone { samples += try converter.finish() }
        let fraction = isDone ? 1 : Double(file.framePosition) / Double(file.length)
        return Piece(samples: samples, fraction: fraction, isLast: isDone)
    }

    private var seconds: Int { Int(Double(file.framePosition) / file.processingFormat.sampleRate) }
}
