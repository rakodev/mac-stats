import XCTest
import SwiftUI
@testable import MacStats

/// Renders the popover, Settings and the menu bar item from fixtures, in light and dark, into
/// `build/snapshots/` for a person to look at. Nothing is compared against reference images: each test
/// checks only that something was drawn, at the expected size, in the requested appearance.
///
/// The test host is never the active app, so AppKit-backed controls (progress bars, checkboxes, the
/// default button) draw in their grey inactive style rather than in the accent or tint colour.
final class SnapshotTests: XCTestCase {
    private static let outputDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("build/snapshots", isDirectory: true)

    private static let scale: CGFloat = 2

    private enum Appearance: String, CaseIterable {
        case light, dark

        var appearance: NSAppearance {
            NSAppearance(named: self == .light ? .aqua : .darkAqua)!
        }
    }

    private var suiteName: String!

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: Self.outputDirectory, withIntermediateDirectories: true)
        suiteName = "com.macstats.tests.\(UUID().uuidString)"
    }

    override func tearDown() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    func testPopover() throws {
        var lowBattery = SystemStats.fixture(percent: 30)
        lowBattery.battery = BatteryStatus(percentage: 8, isCharging: false, isCharged: false, isPluggedIn: false)

        let cases: [(name: String, content: PopoverContent)] = [
            ("0pct-no-battery-no-sensor", .fixture(percent: 0)),
            ("50pct", .fixture(percent: 50)),
            ("85pct-amber", .fixture(percent: 85)),
            ("95pct-coral-fahrenheit", .fixture(percent: 95, unit: .fahrenheit)),
            ("100pct-full-battery", .fixture(percent: 100)),
            ("30pct-low-battery", PopoverContent(stats: lowBattery, temperatureUnit: .celsius))
        ]
        for (name, content) in cases {
            for appearance in Appearance.allCases {
                let view = MenuBarPopoverView(content: content, actions: PopoverActions())
                let size = try snapshot(swiftUI: view, size: nil, appearance: appearance, named: "popover-\(name)-\(appearance)")
                XCTAssertEqual(size.width, MenuBarPopoverView.width, "the popover is a fixed width")
                XCTAssertLessThanOrEqual(size.height, 520, "\(name): the popover must stay compact")
            }
        }
    }

    func testSettings() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let preferences = UserPreferencesManager(defaults: defaults)

        for appearance in Appearance.allCases {
            let view = SettingsView(preferences: preferences, onDismiss: {})
            try snapshot(swiftUI: view, size: SettingsView.windowSize, appearance: appearance, named: "settings-\(appearance)")
            // Tall enough to show every section, for a person reviewing the whole form.
            try snapshot(swiftUI: view, size: CGSize(width: SettingsView.windowSize.width, height: 980), appearance: appearance, named: "settings-full-\(appearance)")
        }

        // One metric left (its switch disabled, with the hint), compact, micro-bars, monochrome.
        MetricKind.allCases.forEach { preferences.setVisible($0, $0 == .cpu) }
        preferences.displayFormat = .compact
        preferences.showsMicroBars = true
        preferences.highlightsHighValues = false
        for appearance in Appearance.allCases {
            let view = SettingsView(preferences: preferences, onDismiss: {})
            try snapshot(swiftUI: view, size: CGSize(width: SettingsView.windowSize.width, height: 980), appearance: appearance, named: "settings-one-metric-compact-\(appearance)")
        }

        // Every metric in compact, wider than the window: the preview scrolls rather than clipping the form.
        MetricKind.allCases.forEach { preferences.setVisible($0, true) }
        for appearance in Appearance.allCases {
            let view = SettingsView(preferences: preferences, onDismiss: {})
            try snapshot(swiftUI: view, size: SettingsView.windowSize, appearance: appearance, named: "settings-all-metrics-compact-\(appearance)")
        }
    }

    func testStatusItem() throws {
        for format in DisplayFormat.allCases {
            for appearance in Appearance.allCases {
                for count in [1, 8] {
                    for percent in [0.0, 50, 100] {
                        try snapshotStatusItem(format: format, count: count, percent: percent, appearance: appearance)
                    }
                }
                try snapshotStatusItem(format: format, count: 8, percent: 50, unit: .fahrenheit, appearance: appearance)
                for percent in [85.0, 95] {
                    try snapshotStatusItem(format: format, count: 8, percent: percent, appearance: appearance)
                    try snapshotStatusItem(format: format, count: 8, percent: percent, highlights: false, appearance: appearance)
                }
                for percent in [50.0, 95] {
                    try snapshotStatusItem(format: format, count: 8, percent: percent, microBars: true, appearance: appearance)
                }
                try snapshotStatusItem(format: format, count: 3, percent: 50, devDot: true, appearance: appearance)
            }
        }
    }

    // MARK: - Rendering

    private func snapshotStatusItem(
        format: DisplayFormat,
        count: Int,
        percent: Double,
        unit: TemperatureUnit = .celsius,
        highlights: Bool = true,
        microBars: Bool = false,
        devDot: Bool = false,
        appearance: Appearance
    ) throws {
        let stats = SystemStats.fixture(percent: percent)
        let kinds = Array(MetricKind.allCases.prefix(count))
        let size = CGSize(width: StatusItemView.width(for: format, kinds: kinds, showsDevDot: devDot), height: NSStatusBar.system.thickness)
        let metrics = kinds.map { StatusItemView.Metric(kind: $0, stats: stats, unit: unit) }
        let view = StatusItemView(frame: CGRect(origin: .zero, size: size))
        view.showsDevDot = devDot
        view.update(metrics: metrics, format: format, highlightsHighValues: highlights, showsMicroBars: microBars)
        XCTAssertEqual(view.preferredWidth, size.width)

        let options = [
            unit == .fahrenheit ? "fahrenheit" : nil,
            highlights ? nil : "monochrome",
            microBars ? "microbars" : nil,
            devDot ? "devdot" : nil
        ].compactMap { $0 }
        let name = (["statusitem", format.rawValue.lowercased(), "\(count)metrics", "\(Int(percent))pct"] + options + ["\(appearance)"]).joined(separator: "-")
        try snapshot(view, size: size, appearance: appearance, named: name)
    }

    /// `size` nil uses the view's fitting size.
    @discardableResult
    private func snapshot<V: View>(swiftUI view: V, size: CGSize?, appearance: Appearance, named name: String) throws -> CGSize {
        // The popover and Settings window draw a background behind the view; a bare hosting view is transparent.
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = appearance.appearance
        let size = size ?? host.fittingSize
        try snapshot(host, size: size, appearance: appearance, named: name)
        return size
    }

    private func snapshot(_ content: NSView, size: CGSize, appearance: Appearance, named name: String) throws {
        XCTAssertGreaterThan(size.width, 0, name)
        XCTAssertGreaterThan(size.height, 0, name)

        let container = BackgroundView(frame: CGRect(origin: .zero, size: size))
        content.frame = container.bounds
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)

        // Never ordered in: the window only gives the views an appearance and a backing to lay out against.
        let window = NSWindow(contentRect: container.bounds, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = appearance.appearance
        window.contentView = container
        container.layoutSubtreeIfNeeded()

        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * Self.scale),
            pixelsHigh: Int(size.height * Self.scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        bitmap.size = size
        appearance.appearance.performAsCurrentDrawingAppearance {
            container.cacheDisplay(in: container.bounds, to: bitmap)
        }

        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]), name)
        try png.write(to: Self.outputDirectory.appendingPathComponent("\(name).png"))

        let written = try XCTUnwrap(NSBitmapImageRep(data: png), name)
        XCTAssertEqual(written.pixelsWide, Int(size.width * Self.scale), name)
        XCTAssertEqual(written.pixelsHigh, Int(size.height * Self.scale), name)
        assertDrawn(written, appearance: appearance, named: name)
    }

    /// The corner shows the background, which proves the appearance took effect; enough pixels away
    /// from it prove the content drew.
    private func assertDrawn(_ bitmap: NSBitmapImageRep, appearance: Appearance, named name: String) {
        guard let corner = bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB) else {
            return XCTFail("\(name): no pixel data")
        }
        switch appearance {
        case .light: XCTAssertGreaterThan(corner.brightnessComponent, 0.7, "\(name): background should be light")
        case .dark: XCTAssertLessThan(corner.brightnessComponent, 0.3, "\(name): background should be dark")
        }

        var drawn = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if abs(pixel.brightnessComponent - corner.brightnessComponent) > 0.25 { drawn += 1 }
            }
        }
        XCTAssertGreaterThan(drawn, 20, "\(name): looks blank")
    }
}

/// The window background, drawn by AppKit in the current appearance, so a snapshot shows light or dark
/// content on the colour it would sit on.
private final class BackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}
