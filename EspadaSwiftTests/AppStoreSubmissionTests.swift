import XCTest

/// What App Store Connect checks on upload, read from the app bundle the tests run inside.
final class AppStoreSubmissionTests: XCTestCase {

    private func privacyManifest() throws -> [String: Any] {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"),
            "PrivacyInfo.xcprivacy is not in the app bundle"
        )
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )
    }

    private func declaredReasons(_ manifest: [String: Any]) -> [String: [String]] {
        let entries = manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
        var out: [String: [String]] = [:]
        for entry in entries {
            guard let type = entry["NSPrivacyAccessedAPIType"] as? String else { continue }
            out[type] = entry["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []
        }
        return out
    }

    func test_privacyManifest_declaresUserDefaultsAndFileTimestampReasons() throws {
        let reasons = declaredReasons(try privacyManifest())
        // UserDefaults / @AppStorage hold the app's own settings.
        XCTAssertEqual(reasons["NSPrivacyAccessedAPICategoryUserDefaults"], ["CA92.1"])
        // Module caches key on size + modification date of files in the app container.
        XCTAssertEqual(reasons["NSPrivacyAccessedAPICategoryFileTimestamp"], ["C617.1"])
    }

    func test_privacyManifest_declaresNoTrackingAndNoCollectedData() throws {
        let manifest = try privacyManifest()
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
    }

    func test_infoPlist_declaresNoNonExemptEncryption() {
        let value = Bundle.main.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption")
        XCTAssertEqual(value as? Bool, false, "missing key means App Store Connect asks on every upload")
    }
}
