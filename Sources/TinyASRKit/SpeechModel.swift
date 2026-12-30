import CTinyASR
import Foundation

/// A tinyasr model in memory. One model can serve several recognitions at once, each in one of its languages.
///
/// The model is freed when nothing uses it any more; recognitions keep it alive.
public final class SpeechModel: Sendable {
    /// The languages this model recognises, as the engine writes them, such as `en` or `uz-Cyrl`.
    public let languages: [String]

    /// The engine's own version number.
    public static let engineVersion = Int(tinyasr_version())
    /// The tinyasr commit this package is built from and tested with.
    public static let engineCommit = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84"

    static var privacyManifest: URL? { Bundle.module.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") }

    /// Used only for calls the engine allows from several threads at once.
    nonisolated(unsafe) let handle: OpaquePointer

    /// Loads a recogniser (`.tzf`, unpacked) and the Silero voice detector (`silero_vad.onnx`) it needs.
    ///
    /// - Parameter threads: how many threads share the work. `nil`: the number of performance cores.
    public static func load(recognizer: URL, voiceDetector: URL, threads: Int? = nil) async throws -> SpeechModel {
        for file in [recognizer, voiceDetector]
        where !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            throw TinyASRError.missingFile(file.lastPathComponent)
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(
                    with: Result {
                        try SpeechModel(
                            recognizer: recognizer, voiceDetector: voiceDetector, threads: threads ?? performanceCores)
                    })
            }
        }
    }

    private init(recognizer: URL, voiceDetector: URL, threads: Int) throws {
        let (loaded, reason) = withEngineError { error, size in
            guarded_load_file(
                recognizer.path(percentEncoded: false), voiceDetector.path(percentEncoded: false),
                UInt32(clamping: max(1, threads)), error, size)
        }
        guard let loaded else { throw TinyASRError.unreadableModel(reason) }
        handle = loaded
        languages = (0..<tinyasr_lang_count(loaded)).compactMap { index in
            tinyasr_lang(loaded, index).map { String(cString: $0) }
        }
    }

    deinit { guarded_free(handle) }

    /// The engine's spelling of `language`, which must be one of `languages`. The engine itself would accept `uz` and
    /// quietly choose a script.
    func code(for language: String) throws -> String {
        guard let code = languages.first(where: { $0.caseInsensitiveCompare(language) == .orderedSame }) else {
            throw TinyASRError.unsupportedLanguage(language, available: languages)
        }
        return code
    }

    /// For the tests: an error inside the engine.
    func failOnPurpose() throws { try engineCall { guarded_fail(handle, $0, $1) } }
}

/// Runs an engine call that can fail inside the engine.
func engineCall<Value>(_ call: (UnsafeMutablePointer<CChar>, Int) -> Value) throws -> Value {
    let (value, reason) = withEngineError(call)
    guard reason.isEmpty else { throw TinyASRError.engineFailed(reason) }
    return value
}

/// Runs an engine call that reports its reason in a text buffer.
func withEngineError<Value>(_ call: (UnsafeMutablePointer<CChar>, Int) -> Value) -> (value: Value, reason: String) {
    withUnsafeTemporaryAllocation(of: CChar.self, capacity: 512) { buffer in
        buffer.initialize(repeating: 0)
        let value = call(buffer.baseAddress!, buffer.count)
        return (value, String(cString: buffer.baseAddress!))
    }
}

/// The fast cores of this device; the slow ones would hold the others up.
private var performanceCores: Int {
    var count: Int32 = 0
    var size = MemoryLayout<Int32>.size
    let result = sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0)
    return result == 0 && count > 0 ? Int(count) : 2
}
