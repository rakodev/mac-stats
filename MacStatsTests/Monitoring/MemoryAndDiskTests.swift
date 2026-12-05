import XCTest
@testable import MacStats

final class MemoryAndDiskTests: XCTestCase {

    private let gibibyte: UInt64 = 1 << 30

    func testMemoryUsedIsAppMemoryPlusWiredPlusCompressed() {
        let used = MemoryUsage.memoryUsedBytes(internalPages: 500_000, purgeablePages: 20_000, wiredPages: 150_000,
                                               compressedPages: 100_000, pageSize: 16_384)

        XCTAssertEqual(used, (480_000 + 150_000 + 100_000) * 16_384)
    }

    func testPurgeableBeyondInternalLeavesNoAppMemory() {
        let used = MemoryUsage.memoryUsedBytes(internalPages: 10, purgeablePages: 20, wiredPages: 3,
                                               compressedPages: 2, pageSize: 4_096)

        XCTAssertEqual(used, 5 * 4_096)
    }

    func testMemoryPercentage() {
        XCTAssertEqual(MemoryUsage(used: 8 * gibibyte, total: 16 * gibibyte).percentage, 50, accuracy: 0.0001)
        XCTAssertEqual(MemoryUsage(used: 20 * gibibyte, total: 16 * gibibyte).percentage, 100)
        XCTAssertEqual(MemoryUsage(used: 1, total: 0).percentage, 0)
    }

    /// Binary units, as Activity Monitor shows memory: 16 GiB reads "16 GB", not "17.18 GB".
    func testMemoryStaysInBinaryUnits() {
        let usage = MemoryUsage(used: 8 * gibibyte, total: 16 * gibibyte)

        XCTAssertEqual(digits(usage.formattedUsed), "8")
        XCTAssertTrue(usage.formattedUsed.hasSuffix("GB"), usage.formattedUsed)
        XCTAssertEqual(digits(usage.formattedTotal), "16")
        XCTAssertTrue(usage.formattedTotal.hasSuffix("GB"), usage.formattedTotal)

        let halfGibibyte = MemoryUsage(used: 512 << 20, total: 16 * gibibyte).formattedUsed
        XCTAssertEqual(digits(halfGibibyte), "512")
        XCTAssertTrue(halfGibibyte.hasSuffix("MB"), halfGibibyte)
    }

    func testZeroBytesReadAsANumber() {
        XCTAssertEqual(digits(MemoryUsage(used: 0, total: 16 * gibibyte).formattedUsed), "0")
        XCTAssertEqual(digits(DiskUsage(total: 1_000, available: 1_000).formattedUsed), "0")
    }

    func testDiskUsedIsTotalMinusAvailable() {
        let disk = DiskUsage(total: 1_000, available: 250)

        XCTAssertEqual(disk.used, 750)
        XCTAssertEqual(disk.percentage, 75, accuracy: 0.0001)
    }

    func testDiskAvailableBeyondTotalReadsEmpty() {
        let disk = DiskUsage(total: 1_000, available: 1_200)

        XCTAssertEqual(disk.used, 0)
        XCTAssertEqual(disk.percentage, 0)
        XCTAssertEqual(DiskUsage(total: 0, available: 0).percentage, 0)
    }

    /// Digits only, so the check holds whatever the locale's decimal separator is.
    private func digits(_ text: String) -> String { text.filter(\.isNumber) }

    func testDiskUsesDecimalUnits() {
        let fourTerabytes = DiskUsage(total: 4_000_000_000_000, available: 3_005_337_415_680)

        XCTAssertEqual(digits(fourTerabytes.formattedTotal), "4", "binary units would read 3.64")
        XCTAssertTrue(fourTerabytes.formattedTotal.hasSuffix("TB"), fourTerabytes.formattedTotal)
        XCTAssertEqual(digits(fourTerabytes.formattedUsed), "99466")
        XCTAssertTrue(fourTerabytes.formattedUsed.hasSuffix("GB"), fourTerabytes.formattedUsed)
        XCTAssertEqual(fourTerabytes.totalGB, 4_000, accuracy: 0.0001)
    }
}
