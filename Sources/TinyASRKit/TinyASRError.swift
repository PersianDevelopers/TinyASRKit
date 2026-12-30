import Foundation

public enum TinyASRError: Error, Equatable {
    /// The file with this name is not where it was said to be.
    case missingFile(String)
    /// The engine refused a model, for this reason: it is damaged, or made for another version.
    case unreadableModel(String)
    /// The language is not one of the model's own codes, which are listed.
    case unsupportedLanguage(String, available: [String])
    /// The audio cannot be read or converted.
    case unreadableAudio(String)
    /// The session was already finished. Start a new one.
    case alreadyFinished
    /// Something went wrong inside the engine, for this reason. This recognition is over; start a new one with the same
    /// model to go on.
    case engineFailed(String)
    /// The engine answered with something this package does not understand.
    case unexpectedResponse(String)
}

extension TinyASRError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missingFile(let name): "The file “\(name)” is missing."
        case .unreadableModel(let reason): "The speech model cannot be used: \(reason)."
        case .unsupportedLanguage(let code, let available):
            "This model does not recognise “\(code)”. It recognises: \(available.joined(separator: ", "))."
        case .unreadableAudio(let reason): "The audio cannot be read: \(reason)."
        case .alreadyFinished: "This recognition has already finished."
        case .engineFailed(let reason): "The speech engine failed: \(reason)."
        case .unexpectedResponse(let response): "The speech engine gave an unexpected answer: \(response)"
        }
    }
}
