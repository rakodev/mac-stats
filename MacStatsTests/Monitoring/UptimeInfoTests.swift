import XCTest
@testable import MacStats

final class UptimeInfoTests: XCTestCase {

    func testShortValueBoundaries() {
        XCTAssertEqual(UptimeInfo(seconds: 0).shortValue, "1m")
        XCTAssertEqual(UptimeInfo(seconds: 119).shortValue, "1m")
        XCTAssertEqual(UptimeInfo(seconds: 3_599).shortValue, "59m")
        XCTAssertEqual(UptimeInfo(seconds: 3_600).shortValue, "1h")
        XCTAssertEqual(UptimeInfo(seconds: 86_399).shortValue, "23h")
        XCTAssertEqual(UptimeInfo(seconds: 86_400).shortValue, "1d")
    }

    func testFormattedBoundaries() {
        XCTAssertEqual(UptimeInfo(seconds: 0).formatted, "1m")
        XCTAssertEqual(UptimeInfo(seconds: 3_599).formatted, "59m")
        XCTAssertEqual(UptimeInfo(seconds: 3_600).formatted, "1h 0m")
        XCTAssertEqual(UptimeInfo(seconds: 86_399).formatted, "23h 59m")
        XCTAssertEqual(UptimeInfo(seconds: 86_400).formatted, "1d 0h")
        XCTAssertEqual(UptimeInfo(seconds: 90_061).formatted, "1d 1h")
    }

    func testUptimeIsTimeSinceBoot() {
        let bootTime = timeval(tv_sec: 1_800_000_000, tv_usec: 500_000)
        let now = Date(timeIntervalSince1970: 1_800_000_000.5 + 90_061)

        let uptime = UptimeInfo(bootTime: bootTime, now: now)

        XCTAssertEqual(uptime.seconds, 90_061, accuracy: 0.001)
        XCTAssertEqual(uptime.formatted, "1d 1h")
    }

    func testClockBeforeBootReadsZero() {
        let bootTime = timeval(tv_sec: 1_800_000_000, tv_usec: 0)

        XCTAssertEqual(UptimeInfo(bootTime: bootTime, now: Date(timeIntervalSince1970: 1_700_000_000)).seconds, 0)
    }
}
