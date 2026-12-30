import AVFoundation
import Testing

@testable import TinyASRKit

@Suite struct SampleConverterTests {
    @Test(arguments: [(8_000.0, 1), (16_000.0, 1), (44_100.0, 2), (48_000.0, 1), (48_000.0, 2), (48_000.0, 4)])
    func anyFormatBecomes16kMono(rate: Double, channels: Int) throws {
        let samples = try convert(tone(rate: rate, channels: channels, loud: Set(0..<channels)))

        #expect(abs(samples.count - 48_000) <= 160)
        #expect(samples.allSatisfy { abs($0) <= 1 })
        // A lost or doubled piece between buffers would add or remove crossings.
        let middle = samples[8_000..<40_000]
        let crossings = zip(middle, middle.dropFirst()).count { $0 < 0 && $1 >= 0 }
        #expect(abs(crossings - 880) <= 2)
        #expect(middle.max() ?? 0 > 0.7, "the volume must stay the same")
    }

    @Test(arguments: [AVAudioCommonFormat.pcmFormatInt16, .pcmFormatInt32], [true, false])
    func wholeNumberSamplesAreRead(kind: AVAudioCommonFormat, interleaved: Bool) throws {
        let format = try #require(
            AVAudioFormat(commonFormat: kind, sampleRate: 48_000, channels: 2, interleaved: interleaved))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        for channel in 0..<2 {
            for frame in 0..<4_800 {
                buffer.int16ChannelData?[channel][frame * buffer.stride] = 16_384
                buffer.int32ChannelData?[channel][frame * buffer.stride] = 1 << 30
            }
        }
        let samples = try convert([buffer])
        #expect(abs(samples[800] - 0.5) < 0.01)
    }

    @Test func aFinishedConverterRefusesMore() throws {
        let buffer = try tone(rate: 48_000, channels: 1, loud: [0])[0]
        let converter = try SampleConverter(from: buffer.format)
        _ = try converter.convert(buffer)
        _ = try converter.finish()
        #expect(throws: TinyASRError.alreadyFinished) { try converter.convert(buffer) }
        #expect(throws: TinyASRError.alreadyFinished) { try converter.finish() }
    }

    /// What a microphone reports when the app may not use it.
    @Test func aFormatWithoutARateIsRefused() throws {
        var description = AudioStreamBasicDescription(
            mSampleRate: 0, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, mBytesPerPacket: 4,
            mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let format = try #require(AVAudioFormat(streamDescription: &description))
        #expect(throws: TinyASRError.self) { try SampleConverter(from: format) }
    }

    @Test(arguments: [2, 4]) func aQuietFirstChannelDoesNotHideTheOthers(channels: Int) throws {
        let samples = try convert(tone(rate: 48_000, channels: channels, loud: Set(1..<channels)))
        #expect(samples.max() ?? 0 > 0.3)
    }

    @Test func anotherFormatIsRefused() throws {
        let converter = try SampleConverter(from: tone(rate: 48_000, channels: 1, loud: [0])[0].format)
        let other = try tone(rate: 44_100, channels: 1, loud: [0])[0]
        #expect(throws: TinyASRError.unreadableAudio("the format changed in the middle")) {
            try converter.convert(other)
        }
    }

    private func convert(_ buffers: [AVAudioPCMBuffer]) throws -> [Float] {
        let converter = try SampleConverter(from: buffers[0].format)
        return try buffers.flatMap(converter.convert) + converter.finish()
    }

    /// Three seconds of 440 Hz in the `loud` channels, in the 1,024-frame buffers a microphone gives.
    private func tone(rate: Double, channels: Int, loud: Set<Int>) throws -> [AVAudioPCMBuffer] {
        let layout = try #require(
            AVAudioChannelLayout(
                layoutTag: channels == 1
                    ? kAudioChannelLayoutTag_Mono
                    : channels == 2
                        ? kAudioChannelLayoutTag_Stereo : kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels)))
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout)
        let total = Int(rate * 3)
        return try stride(from: 0, to: total, by: 1_024).map { start in
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_024))
            buffer.frameLength = AVAudioFrameCount(min(1_024, total - start))
            for channel in 0..<channels {
                for frame in 0..<Int(buffer.frameLength) {
                    let phase = 2 * Double.pi * 440 * Double(start + frame) / rate
                    buffer.floatChannelData![channel][frame] = loud.contains(channel) ? Float(0.8 * sin(phase)) : 0
                }
            }
            return buffer
        }
    }
}
