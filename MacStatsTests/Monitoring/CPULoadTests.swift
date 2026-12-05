import XCTest
@testable import MacStats

final class CPULoadTests: XCTestCase {

    private func core(user: UInt32, system: UInt32 = 0, idle: UInt32, nice: UInt32 = 0) -> CoreTicks {
        CoreTicks(user: user, system: system, idle: idle, nice: nice)
    }

    func testFirstSampleReadsZero() {
        XCTAssertEqual(CPULoad.usage(previous: nil, current: [core(user: 500, idle: 500)]), 0)
    }

    func testBusyShareIncludesUserSystemAndNice() throws {
        let previous = [core(user: 100, system: 50, idle: 800, nice: 50)]
        let current = [core(user: 150, system: 75, idle: 850, nice: 50)]

        let usage = try XCTUnwrap(CPULoad.usage(previous: previous, current: current))
        XCTAssertEqual(usage, 60, accuracy: 0.0001)
    }

    func testCoresAreAggregatedByTicks() throws {
        let previous = [core(user: 0, idle: 0), core(user: 0, idle: 0)]
        let current = [core(user: 100, idle: 0), core(user: 0, idle: 100)]

        let usage = try XCTUnwrap(CPULoad.usage(previous: previous, current: current))
        XCTAssertEqual(usage, 50, accuracy: 0.0001)
    }

    func testCountersNearUInt32MaxWithoutWrapping() throws {
        let previous = [core(user: .max - 300, system: .max - 300, idle: .max - 300, nice: .max - 300)]
        let current = [core(user: .max - 200, system: .max - 300, idle: .max - 100, nice: .max - 300)]

        let usage = try XCTUnwrap(CPULoad.usage(previous: previous, current: current))
        XCTAssertEqual(usage, 100.0 / 3.0, accuracy: 0.0001)
    }

    func testPerCoreCounterWrapCountsTheTicksAcrossTheWrap() throws {
        let previous = [core(user: 10, idle: .max - 49)]
        let current = [core(user: 60, idle: 50)]

        let usage = try XCTUnwrap(CPULoad.usage(previous: previous, current: current))
        XCTAssertEqual(usage, 100.0 / 3.0, accuracy: 0.0001, "idle advanced 100 ticks across the wrap")
    }

    func testSumsAcrossCoresPastTwoToThe32() throws {
        let base: UInt32 = 3_000_000_000
        let previous = Array(repeating: core(user: base, system: base, idle: base, nice: base), count: 16)
        let current = Array(repeating: core(user: base + 25, system: base + 25, idle: base + 50, nice: base), count: 16)

        let usage = try XCTUnwrap(CPULoad.usage(previous: previous, current: current))
        XCTAssertEqual(usage, 50, accuracy: 0.0001)
    }

    func testZeroDeltaIsSkipped() {
        let ticks = [core(user: 100, idle: 100)]
        XCTAssertNil(CPULoad.usage(previous: ticks, current: ticks))
    }

    func testCoreCountChangeIsSkipped() {
        let previous = [core(user: 0, idle: 0)]
        let current = [core(user: 50, idle: 50), core(user: 50, idle: 50)]

        XCTAssertNil(CPULoad.usage(previous: previous, current: current))
    }

    func testCounterThatWentBackwardsIsSkipped() {
        let previous = [core(user: 1_000, idle: 1_000)]
        let current = [core(user: 999, idle: 1_100)]

        XCTAssertNil(CPULoad.usage(previous: previous, current: current))
    }

    func testNoCoresIsSkipped() {
        XCTAssertNil(CPULoad.usage(previous: [], current: []))
    }
}
