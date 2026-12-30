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
    /// Cancelling the task that reads the updates stops the work.
    public func transcribe(_ file: URL, language: String) -> AsyncThrowingStream<FileProgress, any Error> {
        AsyncThrowingStream { continuation in
            let work = Task(priority: .userInitiated) {
                do {
                    let transcriber = try self.fileTranscriber(language: language)
                    var audio = try AudioFileReader(file)
                    while let piece = try audio.next() {
                        try Task.checkCancellation()
                        var words = try await transcriber.push(piece.samples)
                        if piece.isLast { words += try await transcriber.finish() }
                        continuation.yield(FileProgress(words: words, fraction: piece.fraction))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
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
        return try speech.push(samples)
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
