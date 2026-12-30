import Foundation
import Testing

@testable import TinyASRKit

@Suite struct EngineJSONTests {
    @Test func eventsAreDecoded() throws {
        let json = #"""
            [{"type":"commit","words":[{"text":"Hi","start":0.5,"end":0.9},
                                       {"text":"!","start":0.9,"end":1.0,"join":true}]},
             {"type":"partial","open":[{"text":"a","start":1,"end":2}],"tail":[{"text":"b","start":2,"end":3}]},
             {"type":"eou","at":3.1,"p":0.93},
             {"type":"new"}]
            """#
        let events = try EngineJSON.events(json)
        #expect(events.count == 3)
        guard case .final(let words) = events[0], case .provisional(let open) = events[1] else {
            Issue.record("wrong kinds: \(events)")
            return
        }
        #expect(words.text == "Hi!")
        #expect(words.last == Word(text: "!", start: 0.9, end: 1.0, joinsPrevious: true))
        #expect(open.text == "a b")
        #expect(events[2] == .pause(at: 3.1, sentenceEnded: true))
    }

    @Test func anUnsurePauseDoesNotEndTheSentence() throws {
        #expect(
            try EngineJSON.events(#"[{"type":"eou","at":1.0,"p":0.5}]"#) == [.pause(at: 1.0, sentenceEnded: false)])
    }

    @Test func brokenResponsesThrow() {
        #expect(throws: TinyASRError.unexpectedResponse("{")) { try EngineJSON.events("{") }
        #expect(throws: TinyASRError.unexpectedResponse("[{}]")) { try EngineJSON.words("[{}]") }
    }
}
