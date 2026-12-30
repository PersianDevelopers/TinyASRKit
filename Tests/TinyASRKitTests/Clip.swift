import AVFoundation
import Testing

/// A recording with the exact text this version of the engine writes for it.
struct Clip: Sendable, CustomTestStringConvertible {
    let name: String
    let model: String
    let text: String
    var testDescription: String { name }

    static let english = Clip(
        name: "en", model: "en-es-it-pt",
        text: "Many people don't think about them as dinosaurs because they have feathers and can fly.")
    static let georgian = Clip(
        name: "ka", model: "ka-hy",
        text: "Გიზას დიდი პირამიდა 7 საოცრებიდან ჩვენამდე მოღწეული ერთადერთი საოცრებაა.")

    /// Two sentences. The engine leaves out the first in one pass.
    static let icelandicPair = (
        url: Bundle.module.url(forResource: "is", withExtension: "wav", subdirectory: "Clips")!,
        secondSentence: 13.7
    )

    var url: URL { Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Clips")! }

    func samples() throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        precondition(file.processingFormat.sampleRate == 16_000 && file.processingFormat.channelCount == 1)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
}

extension Array {
    func pieces(of size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
