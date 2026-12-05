import XCTest
@testable import MacStats

/// Covers the decision behind `AppInstallation.wasReplacedInPlace`. Too eager and the app restarts under
/// a user who did not ask for it; too shy and an upgrade leaves the old version running.
final class InPlaceUpdateDetectionTests: XCTestCase {

    private func fingerprint(inode: UInt64, cdHash: String?) -> AppInstallation.BinaryFingerprint {
        AppInstallation.BinaryFingerprint(inode: inode, cdHash: cdHash.map { Data($0.utf8) })
    }

    func testReplacementIsDetectedWhenTheFileAndItsCodeIdentityBothChange() {
        let launch = fingerprint(inode: 1, cdHash: "old-build")
        let current = fingerprint(inode: 2, cdHash: "new-build")

        XCTAssertTrue(AppInstallation.wasReplaced(launch: launch, current: current))
    }

    func testUntouchedBundleIsNotAReplacement() {
        let launch = fingerprint(inode: 1, cdHash: "same-build")

        XCTAssertFalse(AppInstallation.wasReplaced(launch: launch, current: launch))
    }

    func testSameBuildCopiedAgainIsNotAReplacement() {
        let launch = fingerprint(inode: 1, cdHash: "same-build")
        let current = fingerprint(inode: 2, cdHash: "same-build")

        XCTAssertFalse(AppInstallation.wasReplaced(launch: launch, current: current))
    }

    /// Halfway through an upgrade the new bundle can be on disk without a readable signature yet, and
    /// quitting into a half-written bundle would leave the user with nothing running.
    func testUnreadableSignatureIsNotYetAReplacement() {
        let launch = fingerprint(inode: 1, cdHash: "old-build")

        XCTAssertFalse(AppInstallation.wasReplaced(launch: launch, current: fingerprint(inode: 2, cdHash: nil)))
        XCTAssertFalse(AppInstallation.wasReplaced(launch: fingerprint(inode: 1, cdHash: nil),
                                                   current: fingerprint(inode: 2, cdHash: "new-build")))
    }

    /// A missing file gives inode 0, and relaunching from a path with nothing at it would fail.
    func testUnusableFingerprintIsNotAReplacement() {
        let usable = fingerprint(inode: 1, cdHash: "old-build")
        let missing = fingerprint(inode: 0, cdHash: nil)

        XCTAssertFalse(AppInstallation.wasReplaced(launch: usable, current: missing))
        XCTAssertFalse(AppInstallation.wasReplaced(launch: missing, current: usable))
    }

    /// The test host is a signed bundle, so it stands in for an installed copy.
    func testFingerprintReadsTheRunningBundle() {
        let running = AppInstallation.fingerprint(ofExecutableAt: AppInstallation.bundleURL)

        XCTAssertTrue(running.isUsable, "the running bundle's executable should be stattable")
        XCTAssertNotNil(running.cdHash, "a signed bundle should report a code directory hash")
        XCTAssertEqual(running, AppInstallation.launchFingerprint)
        XCTAssertFalse(AppInstallation.wasReplacedInPlace())
    }

    func testFingerprintOfMissingBundleIsUnusable() {
        let missing = AppInstallation.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("NoSuchApp-\(UUID().uuidString).app")

        XCTAssertFalse(AppInstallation.fingerprint(ofExecutableAt: missing).isUsable)
    }

    func testDevBuildsNeverWatchForReplacement() {
        XCTAssertTrue(BuildInfo.isDevBuild)
        XCTAssertNil(InPlaceUpdateWatcher())
    }
}
