import Foundation
import Testing

@testable import TinyASRKit

/// App Store Connect refuses apps that use these without a reason.
@Test func thePrivacyManifestNamesWhatIsUsed() throws {
    let url = try #require(SpeechModel.privacyManifest)
    let manifest = try #require(
        PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    let used = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
    #expect(
        Set(used.compactMap { $0["NSPrivacyAccessedAPIType"] as? String }) == [
            "NSPrivacyAccessedAPICategorySystemBootTime", "NSPrivacyAccessedAPICategoryFileTimestamp",
        ])
    #expect(manifest["NSPrivacyTracking"] as? Bool == false)
}
