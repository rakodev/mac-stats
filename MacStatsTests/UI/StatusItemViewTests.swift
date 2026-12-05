import XCTest
@testable import MacStats

final class StatusItemViewTests: XCTestCase {
    private typealias Metric = StatusItemView.Metric

    func testMissingPercentageShowsDashes() {
        XCTAssertEqual(Metric(kind: .battery, percentage: nil).formattedValue, "--%")
    }

    func testNonFiniteValuesShowDashesInsteadOfTrapping() {
        XCTAssertEqual(Metric(kind: .cpu, percentage: .nan).formattedValue, "--%")
        XCTAssertEqual(Metric(kind: .temperature, celsius: .infinity, unit: .celsius).formattedValue, "--°")
        XCTAssertEqual(Metric(kind: .temperature, celsius: 1e300, unit: .fahrenheit).formattedValue, "--°")
    }

    /// Unpadded: the view right-aligns each value in its slot.
    func testPercentageIsRoundedWithoutPadding() {
        XCTAssertEqual(Metric(kind: .cpu, percentage: 12.4).formattedValue, "12%")
        XCTAssertEqual(Metric(kind: .cpu, percentage: 12.5).formattedValue, "13%")
        XCTAssertEqual(Metric(kind: .cpu, percentage: 5).formattedValue, "5%")
    }

    func testPercentageIsClampedToZeroAndOneHundred() {
        XCTAssertEqual(Metric(kind: .cpu, percentage: -3).formattedValue, "0%")
        XCTAssertEqual(Metric(kind: .cpu, percentage: 140).formattedValue, "100%")
        XCTAssertEqual(Metric(kind: .cpu, percentage: 99.6).formattedValue, "100%")
    }

    func testTemperatureShowsADegreeSignWithoutTheUnit() {
        XCTAssertEqual(Metric(kind: .temperature, celsius: 44.4, unit: .celsius).formattedValue, "44°")
        XCTAssertEqual(Metric(kind: .temperature, celsius: 44.6, unit: .celsius).formattedValue, "45°")
        XCTAssertEqual(Metric(kind: .temperature, celsius: nil, unit: .celsius).formattedValue, "--°")
    }

    func testFahrenheitIsConvertedFromCelsius() {
        XCTAssertEqual(Metric(kind: .temperature, celsius: 0, unit: .fahrenheit).formattedValue, "32°")
        XCTAssertEqual(Metric(kind: .temperature, celsius: 50, unit: .fahrenheit).formattedValue, "122°")
        XCTAssertEqual(Metric(kind: .temperature, celsius: 100, unit: .fahrenheit).formattedValue, "212°")
    }

    func testTextIsShownAsIs() {
        XCTAssertEqual(Metric(kind: .memoryPressure, text: "Warn").formattedValue, "Warn")
        XCTAssertEqual(Metric(kind: .uptime, text: "3h").formattedValue, "3h")
    }

    func testMetricsAreReadFromTheMatchingStats() {
        let stats = SystemStats.fixture(percent: 50)
        let values = MetricKind.allCases.map { Metric(kind: $0, stats: stats, unit: .celsius).formattedValue }

        XCTAssertEqual(values, ["50%", "50%", "50%", "50°", "50%", "Fair", "Warn", "3h"])
    }

    func testMissingSensorsReadAsDashes() {
        let stats = SystemStats.fixture(percent: 0)

        XCTAssertEqual(Metric(kind: .temperature, stats: stats, unit: .celsius).formattedValue, "--°")
        XCTAssertEqual(Metric(kind: .battery, stats: stats, unit: .celsius).formattedValue, "--%")
    }

    func testMetricsCarryTheirLevelFromTheStats() {
        let stats = SystemStats.fixture(percent: 95)

        XCTAssertEqual(Metric(kind: .cpu, stats: stats, unit: .celsius).level, .critical)
        XCTAssertEqual(Metric(kind: .battery, stats: stats, unit: .celsius).level, .normal)
        XCTAssertEqual(Metric(kind: .uptime, stats: stats, unit: .celsius).level, .normal)
    }

    // MARK: - Fit and width

    /// Every value a metric can show fits the box it is right-aligned in, in both formats.
    func testEveryValueFitsItsSlot() {
        let stats = [0.0, 5, 50, 85, 95, 100].map(SystemStats.fixture(percent:))
        for format in DisplayFormat.allCases {
            let font = StatusItemView.valueFont(for: format)
            for kind in MetricKind.allCases {
                let values = stats.flatMap { stats in
                    TemperatureUnit.allCases.map { Metric(kind: kind, stats: stats, unit: $0).formattedValue }
                } + StatusItemView.widestValues(for: kind)
                let box = StatusItemView.valueWidth(for: kind, format: format)
                XCTAssertLessThanOrEqual(box, StatusItemView.slotWidth(for: kind, format: format))
                for text in values {
                    let width = (text as NSString).size(withAttributes: [.font: font]).width
                    XCTAssertLessThanOrEqual(width, box, "\(text) for \(kind) in \(format)")
                }
            }
        }
    }

    func testTheNamedWidestValuesAreCovered() {
        XCTAssertTrue(StatusItemView.widestValues(for: .cpu).contains("100%"))
        XCTAssertTrue(StatusItemView.widestValues(for: .memoryPressure).contains("Warn"))
        XCTAssertTrue(StatusItemView.widestValues(for: .memoryPressure).contains("Crit"))
        XCTAssertTrue(StatusItemView.widestValues(for: .uptime).contains("100d"), "wider than 12d")
        let temperatureFont = StatusItemView.valueFont(for: .vertical)
        XCTAssertLessThanOrEqual(("122°" as NSString).size(withAttributes: [.font: temperatureFont]).width,
                                 StatusItemView.valueWidth(for: .temperature, format: .vertical))
    }

    func testWidthGrowsPerMetric() {
        for format in DisplayFormat.allCases {
            let one = StatusItemView.width(for: format, kinds: [.cpu], showsDevDot: false)
            let three = StatusItemView.width(for: format, kinds: [.cpu, .memory, .disk], showsDevDot: false)
            let all = StatusItemView.width(for: format, kinds: MetricKind.allCases, showsDevDot: false)
            XCTAssertLessThan(one, three)
            XCTAssertLessThan(three, all)
        }
    }

    /// Fixed numbers, so a layout change that widens the item is a deliberate one.
    func testDefaultMetricsWidths() {
        let defaults: [MetricKind] = [.cpu, .memory, .disk]
        XCTAssertEqual(StatusItemView.width(for: .vertical, kinds: defaults, showsDevDot: false), 117)
        XCTAssertEqual(StatusItemView.width(for: .compact, kinds: defaults, showsDevDot: false), 180)
    }

    func testShortValuesGetNarrowerSlotsThanPercentages() {
        for format in DisplayFormat.allCases {
            XCTAssertLessThan(StatusItemView.slotWidth(for: .thermalPressure, format: format), StatusItemView.slotWidth(for: .cpu, format: format))
        }
    }

    func testTheDevDotAddsRoomForItself() {
        for format in DisplayFormat.allCases {
            XCTAssertEqual(
                StatusItemView.width(for: format, kinds: [.cpu, .memory], showsDevDot: true),
                StatusItemView.width(for: format, kinds: [.cpu, .memory], showsDevDot: false) + 6
            )
        }
    }

    func testWidthNeverCollapsesBelowOneSlot() {
        for format in DisplayFormat.allCases {
            XCTAssertEqual(StatusItemView.width(for: format, kinds: []), StatusItemView.width(for: format, kinds: [.cpu]))
        }
    }

    // MARK: - Redraws

    func testUpdateRedrawsOnlyWhenTheDrawnTextChanges() {
        let view = StatusItemView(frame: .zero)
        view.showsDevDot = false

        XCTAssertTrue(view.update(metrics: [Metric(kind: .cpu, percentage: 12.3)], format: .vertical))
        XCTAssertFalse(view.update(metrics: [Metric(kind: .cpu, percentage: 12.4)], format: .vertical), "both draw 12%")
        XCTAssertTrue(view.update(metrics: [Metric(kind: .cpu, percentage: 13)], format: .vertical))
        XCTAssertTrue(view.update(metrics: [Metric(kind: .cpu, percentage: 13)], format: .compact))
        XCTAssertEqual(view.preferredWidth, StatusItemView.width(for: .compact, kinds: [.cpu], showsDevDot: false))

        XCTAssertTrue(view.update(metrics: [Metric(kind: .cpu, percentage: 13), Metric(kind: .uptime, text: "3h")], format: .compact))
        XCTAssertEqual(view.preferredWidth, StatusItemView.width(for: .compact, kinds: [.cpu, .uptime], showsDevDot: false))
    }

    func testLevelOnlyRedrawsWhileHighValuesAreHighlighted() {
        let view = StatusItemView(frame: .zero)
        let calm = [Metric(kind: .cpu, percentage: 85, level: .normal)]
        let hot = [Metric(kind: .cpu, percentage: 85, level: .warning)]

        XCTAssertTrue(view.update(metrics: calm, format: .vertical, highlightsHighValues: false))
        XCTAssertFalse(view.update(metrics: hot, format: .vertical, highlightsHighValues: false), "monochrome either way")
        XCTAssertTrue(view.update(metrics: hot, format: .vertical, highlightsHighValues: true))
    }

    func testMicroBarsRedrawOnlyWhenTheyVisiblyMove() {
        let view = StatusItemView(frame: .zero)

        XCTAssertTrue(view.update(metrics: [Metric(kind: .cpu, percentage: 40.2)], format: .vertical, showsMicroBars: false))
        XCTAssertTrue(view.update(metrics: [Metric(kind: .cpu, percentage: 40.2)], format: .vertical, showsMicroBars: true))
        XCTAssertFalse(view.update(metrics: [Metric(kind: .cpu, percentage: 40.3)], format: .vertical, showsMicroBars: true))

        let uptime = [Metric(kind: .uptime, text: "3h")]
        XCTAssertTrue(view.update(metrics: uptime, format: .vertical, showsMicroBars: false))
        XCTAssertFalse(view.update(metrics: uptime, format: .vertical, showsMicroBars: true), "a metric without a scale draws no bar")
    }

    // MARK: - Accessibility

    func testAccessibilityLabelReadsTheShownMetrics() {
        let view = StatusItemView(frame: .zero)
        var stats = SystemStats.fixture(percent: 50)
        stats.temperature = TemperatureReading(celsius: 44, sensorName: "CPU Die")
        let kinds: [MetricKind] = [.cpu, .temperature, .memoryPressure, .uptime]
        view.update(metrics: kinds.map { Metric(kind: $0, stats: stats, unit: .celsius) }, format: .vertical)
        view.onClick = { _ in }

        XCTAssertTrue(view.isAccessibilityElement())
        XCTAssertEqual(view.accessibilityRole(), .button)
        XCTAssertEqual(view.accessibilityLabel(), "MacStats, CPU 50%, Temperature 44 °C, Memory Pressure Warning, Uptime 3h 20m")
    }

    func testAccessibilityLabelSaysUnavailableInsteadOfDashes() {
        let view = StatusItemView(frame: .zero)
        view.update(metrics: [Metric(kind: .battery, percentage: nil)], format: .compact)

        XCTAssertEqual(view.accessibilityLabel(), "MacStats, Battery unavailable")
    }

    func testAccessibilityPressOpensThePopoverAndShowMenuTheMenu() {
        let view = StatusItemView(frame: .zero)
        var clicks: [Bool] = []
        view.onClick = { clicks.append($0) }

        XCTAssertTrue(view.accessibilityPerformPress())
        XCTAssertTrue(view.accessibilityPerformShowMenu())
        XCTAssertEqual(clicks, [false, true])
    }

    /// The Settings preview has no click handler and must not pose as a working button.
    func testAPreviewWithoutAClickHandlerIsReadOnly() {
        let view = StatusItemView(frame: .zero)

        XCTAssertEqual(view.accessibilityRole(), .image)
        XCTAssertFalse(view.accessibilityPerformPress())
        XCTAssertFalse(view.accessibilityPerformShowMenu())
    }

    func testSymbolChangesOnlyRedrawTheCompactFormat() {
        func temperature(_ celsius: Double) -> [Metric] {
            var stats = SystemStats.fixture(percent: 50)
            stats.temperature = TemperatureReading(celsius: celsius, sensorName: "CPU Die")
            return [Metric(kind: .temperature, stats: stats, unit: .celsius)]
        }
        let view = StatusItemView(frame: .zero)
        let cool = temperature(49.9)
        let warmer = temperature(50.1)
        XCTAssertNotEqual(cool[0].symbolName, warmer[0].symbolName, "thermometer.low, then medium")

        XCTAssertTrue(view.update(metrics: cool, format: .vertical))
        XCTAssertFalse(view.update(metrics: warmer, format: .vertical), "both draw 50° and no icon")
        XCTAssertTrue(view.update(metrics: cool, format: .compact))
        XCTAssertTrue(view.update(metrics: warmer, format: .compact), "the icon changes")
    }
}
