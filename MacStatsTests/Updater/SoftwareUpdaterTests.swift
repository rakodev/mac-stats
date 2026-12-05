import XCTest
@testable import MacStats

final class SoftwareUpdaterTests: XCTestCase {

    /// The test host is the Debug app, so this also proves the partial Info.plist reaches Debug builds.
    func testBundleCarriesTheSparkleConfiguration() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)

        XCTAssertEqual(info["SUFeedURL"] as? String, "https://github.com/rakodev/mac-stats/releases/latest/download/appcast.xml")
        let publicKey = try XCTUnwrap(info["SUPublicEDKey"] as? String)
        XCTAssertEqual(Data(base64Encoded: publicKey)?.count, 32, "SUPublicEDKey should be a base64 Ed25519 public key")
        XCTAssertEqual(info["SUEnableAutomaticChecks"] as? Bool, true)
        XCTAssertEqual(info["SUAutomaticallyUpdate"] as? Bool, true)
        XCTAssertEqual(info["SUAllowsAutomaticUpdates"] as? Bool, true)
    }

    @MainActor
    func testUpdaterNeverStartsUnderTheTestHost() {
        SoftwareUpdater.shared.start(onWillInstall: {})

        XCTAssertFalse(SoftwareUpdater.shared.isRunning)
    }
}
