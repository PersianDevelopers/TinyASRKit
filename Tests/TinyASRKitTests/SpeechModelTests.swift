import Foundation
import Testing

@testable import TinyASRKit

@Suite struct SpeechModelTests {
    @Test func loadsAModelAndListsItsLanguages() async throws {
        #expect(try await TestData.model("ka-hy").languages == ["ka", "hy"])
    }

    @Test func engineIsTheVersionWeTested() {
        #expect(SpeechModel.engineVersion == 10)
    }

    @Test func aMissingFileIsNamed() async {
        await #expect(throws: TinyASRError.missingFile("nothing.tzf")) {
            try await SpeechModel.load(
                recognizer: URL(filePath: "/tmp/nothing.tzf"), voiceDetector: TestData.voiceDetector)
        }
        await #expect(throws: TinyASRError.missingFile("nothing.onnx")) {
            try await SpeechModel.load(
                recognizer: TestData.folder.appending(path: "ka-hy.tzf"),
                voiceDetector: URL(filePath: "/tmp/nothing.onnx"))
        }
    }

    @Test(arguments: [0, 100, 1_000_000]) func aDamagedModelIsAnErrorNotACrash(keeping bytes: Int) async throws {
        let whole = try Data(contentsOf: TestData.folder.appending(path: "ka-hy.tzf"), options: .alwaysMapped)
        let damaged = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).tzf")
        try Data(whole.prefix(bytes)).write(to: damaged)
        defer { try? FileManager.default.removeItem(at: damaged) }

        let error = await #expect(throws: TinyASRError.self) {
            try await SpeechModel.load(recognizer: damaged, voiceDetector: TestData.voiceDetector)
        }
        guard case .unreadableModel(let reason) = error else {
            Issue.record("expected .unreadableModel, got \(String(describing: error))")
            return
        }
        #expect(!reason.isEmpty)
        #expect(!reason.contains("/"), "the reason must not give away a path: \(reason)")
    }

    @Test func errorsAreReadable() {
        #expect(
            TinyASRError.unsupportedLanguage("xx", available: ["ka", "hy"]).errorDescription
                == "This model does not recognise “xx”. It recognises: ka, hy.")
    }
}
