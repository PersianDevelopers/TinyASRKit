import AVFoundation

/// Turns audio from a microphone or a file into what the engine needs: 16 kHz, one channel.
///
/// Not thread-safe. Use one for each stream of audio, and push its buffers in order: it remembers the end of each
/// buffer to join it to the next.
public final class SampleConverter {
    private let input: AVAudioFormat
    private let mono: AVAudioFormat
    private let output = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private let converter: AVAudioConverter
    private var isFinished = false

    public init(from format: AVAudioFormat) throws {
        guard format.sampleRate > 0, format.channelCount > 0,
            [.pcmFormatFloat32, .pcmFormatInt16, .pcmFormatInt32].contains(format.commonFormat),
            let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
            let converter = AVAudioConverter(from: mono, to: output)
        else { throw TinyASRError.unreadableAudio("this audio format is not supported") }
        self.mono = mono
        self.converter = converter
        input = format
    }

    /// The samples that are ready. A few stay behind until the next buffer.
    public func convert(_ buffer: AVAudioPCMBuffer) throws -> [Float] {
        if isFinished { throw TinyASRError.alreadyFinished }
        guard buffer.format == input else {
            throw TinyASRError.unreadableAudio("the format changed in the middle")
        }
        return try run(Input(try mixed(buffer)), capacity: buffer.frameLength)
    }

    /// The last samples, once there are no more buffers. The converter cannot be used after this.
    public func finish() throws -> [Float] {
        if isFinished { throw TinyASRError.alreadyFinished }
        isFinished = true
        return try run(Input(nil), capacity: 0)
    }

    /// The average of all channels. `AVAudioConverter` keeps only the first of three or more, which may be silent.
    private func mixed(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        guard let result = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: max(buffer.frameLength, 1)) else {
            throw TinyASRError.unreadableAudio("not enough memory")
        }
        result.frameLength = buffer.frameLength
        let target = UnsafeMutableBufferPointer(start: result.floatChannelData![0], count: Int(buffer.frameLength))
        target.initialize(repeating: 0)
        let channels = Int(input.channelCount)

        func add<Sample>(
            _ data: UnsafePointer<UnsafeMutablePointer<Sample>>, _ value: (Sample) -> Float
        ) {
            for channel in 0..<channels {
                let source = data[channel]
                for frame in target.indices { target[frame] += value(source[frame * buffer.stride]) / Float(channels) }
            }
        }
        if let data = buffer.floatChannelData {
            add(data) { $0 }
        } else if let data = buffer.int16ChannelData {
            add(data) { Float($0) / 32_768 }
        } else if let data = buffer.int32ChannelData {
            add(data) { Float($0) / 2_147_483_648 }
        }
        return result
    }

    /// Hands the converter one buffer, or the end of the audio, and collects everything it gives back.
    private func run(_ next: Input, capacity: AVAudioFrameCount) throws -> [Float] {
        let frames = AVAudioFrameCount(Double(capacity) * output.sampleRate / input.sampleRate) + 1_024
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: frames) else {
            throw TinyASRError.unreadableAudio("not enough memory")
        }
        var samples: [Float] = []
        while true {
            var failure: NSError?
            let status = converter.convert(to: converted, error: &failure) { _, status in next.take(status) }
            if status == .error {
                throw TinyASRError.unreadableAudio(failure?.localizedDescription ?? "it cannot be converted")
            }
            samples.append(
                contentsOf: UnsafeBufferPointer(
                    start: converted.floatChannelData![0], count: Int(converted.frameLength)))
            if status != .haveData || converted.frameLength == 0 { return samples }
        }
    }

    /// The converter asks for its input from a closure, on this same thread, before `convert` returns.
    private final class Input: @unchecked Sendable {
        private var buffer: AVAudioPCMBuffer?
        private let isEnd: Bool

        init(_ buffer: AVAudioPCMBuffer?) {
            self.buffer = buffer
            isEnd = buffer == nil
        }

        func take(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            defer { buffer = nil }
            status.pointee = buffer != nil ? .haveData : isEnd ? .endOfStream : .noDataNow
            return buffer
        }
    }
}
