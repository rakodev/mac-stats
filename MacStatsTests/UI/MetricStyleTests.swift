import XCTest
import AppKit
@testable import MacStats

final class MetricStyleTests: XCTestCase {

    // MARK: - Levels

    func testLoadsTurnAmberFromEightyAndCoralFromNinety() {
        XCTAssertEqual(MetricLevel(load: 0), .normal)
        XCTAssertEqual(MetricLevel(load: 79.9), .normal)
        XCTAssertEqual(MetricLevel(load: 80), .warning)
        XCTAssertEqual(MetricLevel(load: 89.9), .warning)
        XCTAssertEqual(MetricLevel(load: 90), .critical)
        XCTAssertEqual(MetricLevel(load: 100), .critical)
    }

    func testTemperatureHasItsOwnBands() {
        XCTAssertEqual(MetricLevel(celsius: 80), .normal, "ordinary load on Apple silicon")
        XCTAssertEqual(MetricLevel(celsius: 85), .warning)
        XCTAssertEqual(MetricLevel(celsius: 95), .critical)
    }

    func testAFullBatteryIsNeverAlarming() {
        func level(_ percentage: Double, pluggedIn: Bool, charged: Bool = false) -> MetricLevel {
            MetricLevel(battery: BatteryStatus(percentage: percentage, isCharging: pluggedIn && !charged, isCharged: charged, isPluggedIn: pluggedIn))
        }

        XCTAssertEqual(level(100, pluggedIn: true, charged: true), .normal)
        XCTAssertEqual(level(100, pluggedIn: false), .normal)
        XCTAssertEqual(level(95, pluggedIn: false), .normal)
        XCTAssertEqual(level(21, pluggedIn: false), .normal)
        XCTAssertEqual(level(20, pluggedIn: false), .warning)
        XCTAssertEqual(level(10, pluggedIn: false), .critical)
        XCTAssertEqual(level(5, pluggedIn: true), .normal, "charging, so not a warning")
    }

    func testPressures() {
        XCTAssertEqual(MetricLevel(ThermalPressureLevel.nominal), .normal)
        XCTAssertEqual(MetricLevel(ThermalPressureLevel.fair), .normal)
        XCTAssertEqual(MetricLevel(ThermalPressureLevel.serious), .warning)
        XCTAssertEqual(MetricLevel(ThermalPressureLevel.critical), .critical)
        XCTAssertEqual(MetricLevel(ThermalPressureLevel.unknown), .normal)
        XCTAssertEqual(MetricLevel(MemoryPressureLevel.normal), .normal)
        XCTAssertEqual(MetricLevel(MemoryPressureLevel.warning), .warning)
        XCTAssertEqual(MetricLevel(MemoryPressureLevel.critical), .critical)
    }

    func testStatsAtOneHundredPercentLeaveAFullChargedBatteryCalm() {
        let stats = SystemStats.fixture(percent: 100)

        XCTAssertEqual(stats.level(of: .cpu), .critical)
        XCTAssertEqual(stats.level(of: .disk), .critical)
        XCTAssertEqual(stats.level(of: .battery), .normal)
        XCTAssertEqual(stats.level(of: .uptime), .normal)
    }

    func testMissingReadingsAreNormal() {
        let stats = SystemStats.fixture(percent: 0)

        XCTAssertEqual(stats.level(of: .temperature), .normal)
        XCTAssertEqual(stats.level(of: .battery), .normal)
        XCTAssertNil(stats.fraction(of: .temperature))
        XCTAssertNil(stats.fraction(of: .battery))
    }

    func testFractionsAreClampedAndOnlyForScaledMetrics() {
        var stats = SystemStats.fixture(percent: 50)
        stats.cpuUsage = 140

        XCTAssertEqual(stats.fraction(of: .cpu), 1)
        XCTAssertEqual(stats.fraction(of: .memory), 0.5)
        XCTAssertNil(stats.fraction(of: .uptime))
        XCTAssertNil(stats.fraction(of: .memoryPressure))
    }

    // MARK: - Mood

    func testMoodFollowsTheHottestLiveReading() {
        XCTAssertEqual(Mood(.fixture(percent: 0)), .calm)
        XCTAssertEqual(Mood(.fixture(percent: 50)), .warm, "memory pressure warning")
        XCTAssertEqual(Mood(.fixture(percent: 95)), .underPressure)
    }

    func testAFullDiskOrLowBatteryDoesNotChangeTheMood() {
        var stats = SystemStats.fixture(percent: 0)
        stats.diskUsage = DiskUsage(used: 95, total: 100, percentage: 95)
        stats.battery = BatteryStatus(percentage: 5, isCharging: false, isCharged: false, isPluggedIn: false)

        XCTAssertEqual(Mood(stats), .calm)
    }

    // MARK: - Symbols and colours

    func testSymbolsFollowTheReading() {
        var stats = SystemStats.fixture(percent: 50)
        XCTAssertEqual(stats.symbolName(for: .memory), "memorychip")
        XCTAssertEqual(stats.symbolName(for: .battery), "battery.50")
        XCTAssertEqual(stats.symbolName(for: .temperature), "thermometer.medium")

        stats.battery = BatteryStatus(percentage: 30, isCharging: true, isCharged: false, isPluggedIn: true)
        stats.temperature = TemperatureReading(celsius: 40, sensorName: "CPU Die")
        XCTAssertEqual(stats.symbolName(for: .battery), "battery.100.bolt")
        XCTAssertEqual(stats.symbolName(for: .temperature), "thermometer.low")

        stats.temperature = TemperatureReading(celsius: 90, sensorName: "CPU Die")
        XCTAssertEqual(stats.symbolName(for: .temperature), "thermometer.high")
    }

    /// A misspelt symbol draws nothing at all, silently.
    func testEverySymbolExists() {
        var names = Set(MetricKind.allCases.map(\.symbolName))
        names.formUnion(["battery.0", "battery.25", "battery.50", "battery.75", "battery.100", "battery.100.bolt",
                         "thermometer.low", "thermometer.medium", "thermometer.high", "chevron.right", "gearshape.fill"])
        names.formUnion([Mood.calm, .warm, .underPressure].map(\.symbolName))

        for name in names {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
        }
    }

    func testEveryMetricHasItsOwnColour() {
        let colours = MetricKind.allCases.map { NSColor(resource: $0.color).usingColorSpace(.sRGB) }

        XCTAssertFalse(colours.contains(nil))
        XCTAssertEqual(Set(colours.compactMap { $0.map { "\($0.redComponent)-\($0.greenComponent)-\($0.blueComponent)" } }).count, MetricKind.allCases.count)
    }

    // MARK: - Popover rows

    func testPopoverRowsReadAlike() {
        var stats = SystemStats.fixture(percent: 50)
        stats.cpuUsage = 42.4
        stats.temperature = TemperatureReading(celsius: 44.2, sensorName: "CPU Die")

        XCTAssertEqual(PopoverRow(kind: .cpu, content: PopoverContent(stats: stats, temperatureUnit: .celsius)).value, "42%")
        XCTAssertEqual(PopoverRow(kind: .temperature, content: PopoverContent(stats: stats, temperatureUnit: .celsius)).value, "44 °C")
        XCTAssertEqual(PopoverRow(kind: .temperature, content: PopoverContent(stats: stats, temperatureUnit: .fahrenheit)).value, "112 °F")
        XCTAssertEqual(PopoverRow(kind: .uptime, content: PopoverContent(stats: stats, temperatureUnit: .celsius)).value, "3h 20m")
    }

    func testPopoverShowsUnavailableReadingsPlainly() {
        let content = PopoverContent.fixture(percent: 0)
        let temperature = PopoverRow(kind: .temperature, content: content)
        let battery = PopoverRow(kind: .battery, content: content)

        XCTAssertEqual(temperature.value, "Unavailable")
        XCTAssertFalse(temperature.isAvailable)
        XCTAssertNil(temperature.fraction)
        XCTAssertEqual(battery.value, "Unavailable")
    }

    func testEveryMetricIsEitherACardOrAPill() {
        XCTAssertEqual(Set(MenuBarPopoverView.cardKinds + MenuBarPopoverView.pillKinds), Set(MetricKind.allCases))
        XCTAssertEqual(MenuBarPopoverView.cardKinds, [.cpu, .memory, .disk, .temperature])
    }
}
