import XCTest
@testable import MacStats

/// If Xcode ever stops setting the environment `BuildInfo.isHostingTests` reads, every test run would
/// launch the real app again: a second status item, and the running dev copy quit.
final class TestHostLaunchTests: XCTestCase {

    func testTestHostLaunchesWithoutTheMenuBar() throws {
        XCTAssertTrue(BuildInfo.isHostingTests)

        let delegate = try XCTUnwrap(AppDelegate.current, "the app delegate should have finished launching")
        XCTAssertNil(delegate.menuBarController)
    }
}
