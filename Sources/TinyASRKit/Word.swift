import Foundation

/// One recognised word, with any punctuation written against it.
public struct Word: Sendable, Hashable {
    public let text: String
    /// Seconds from the start of the audio.
    public let start: TimeInterval
    /// Seconds from the start of the audio.
    public let end: TimeInterval
    /// Written without a space before it, as in Chinese or Khmer.
    public let joinsPrevious: Bool

    public init(text: String, start: TimeInterval, end: TimeInterval, joinsPrevious: Bool = false) {
        self.text = text
        self.start = start
        self.end = end
        self.joinsPrevious = joinsPrevious
    }

    func moved(by seconds: TimeInterval) -> Word {
        Word(text: text, start: start + seconds, end: end + seconds, joinsPrevious: joinsPrevious)
    }
}

extension Sequence where Element == Word {
    /// The words as a reader would see them, with spaces only where the language has them.
    public var text: String {
        reduce(into: "") { text, word in
            if !text.isEmpty, !word.joinsPrevious { text += " " }
            text += word.text
        }
    }
}
