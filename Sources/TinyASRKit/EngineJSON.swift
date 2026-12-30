import Foundation

/// The engine's answers, which are JSON text.
enum EngineJSON {
    static func words(_ json: String) throws -> [Word] {
        try decode([EngineWord].self, from: json).map(\.word)
    }

    static func events(_ json: String) throws -> [LiveEvent] {
        try decode([EngineEvent].self, from: json).compactMap(\.event)
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, from json: String) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: Data(json.utf8))
        } catch {
            throw TinyASRError.unexpectedResponse(String(json.prefix(200)))
        }
    }
}

private struct EngineWord: Decodable {
    let text: String
    let start: Double
    let end: Double
    let join: Bool?

    var word: Word { Word(text: text, start: start, end: end, joinsPrevious: join ?? false) }
}

private struct EngineEvent: Decodable {
    /// `nil` for a kind of event this package does not know, which a newer engine may send.
    let event: LiveEvent?

    private enum Key: String, CodingKey { case type, words, open, tail, at, p }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        func words(_ key: Key) throws -> [Word] { try values.decode([EngineWord].self, forKey: key).map(\.word) }

        event =
            switch try values.decode(String.self, forKey: .type) {
            case "commit": .final(try words(.words))
            case "partial": .provisional(try words(.open) + words(.tail))
            case "eou":
                .pause(
                    at: try values.decode(Double.self, forKey: .at),
                    sentenceEnded: try values.decode(Double.self, forKey: .p) > 0.5)
            default: nil
            }
    }
}
