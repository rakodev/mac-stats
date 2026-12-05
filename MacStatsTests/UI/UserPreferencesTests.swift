import XCTest
@testable import MacStats

/// Each test gets its own defaults suite, so nothing reaches the dev or release preferences.
final class UserPreferencesTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "com.macstats.tests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
    }

    /// Renaming a key silently resets that setting for every existing user.
    func testMetricKeysAreTheOnesEarlierVersionsWrote() {
        XCTAssertEqual(MetricKind.allCases.map(\.defaultsKey), [
            "showCPU", "showMemory", "showDisk", "showTemperature",
            "showBattery", "showThermalPressure", "showMemoryPressure", "showUptime"
        ])
    }

    func testFreshInstallDefaults() {
        let preferences = UserPreferencesManager(defaults: defaults)

        XCTAssertEqual(preferences.displayFormat, .vertical)
        XCTAssertEqual(preferences.refreshInterval, .twoSeconds)
        XCTAssertEqual(preferences.temperatureUnit, .celsius)
        XCTAssertEqual(preferences.orderedVisibleMetrics, [.cpu, .memory, .disk])
        XCTAssertTrue(preferences.wantsLaunchAtLogin)
        XCTAssertTrue(preferences.highlightsHighValues, "colour when hot is on until switched off")
        XCTAssertFalse(preferences.showsMicroBars)
    }

    func testReadsSettingsSavedByEarlierVersions() {
        defaults.set("Compact", forKey: "displayFormat")
        defaults.set(5.0, forKey: "refreshInterval")
        defaults.set("Fahrenheit", forKey: "temperatureUnit")
        defaults.set(false, forKey: "launchAtLogin")
        defaults.set(false, forKey: "showMemory")
        defaults.set(true, forKey: "showUptime")

        let preferences = UserPreferencesManager(defaults: defaults)

        XCTAssertEqual(preferences.displayFormat, .compact)
        XCTAssertEqual(preferences.refreshInterval, .fiveSeconds)
        XCTAssertEqual(preferences.temperatureUnit, .fahrenheit)
        XCTAssertFalse(preferences.wantsLaunchAtLogin)
        XCTAssertEqual(preferences.orderedVisibleMetrics, [.cpu, .disk, .uptime])
    }

    func testChangesPersistUnderTheSameKeys() {
        let preferences = UserPreferencesManager(defaults: defaults)
        preferences.displayFormat = .compact
        preferences.refreshInterval = .tenSeconds
        preferences.temperatureUnit = .fahrenheit
        preferences.setVisible(.battery, true)
        preferences.setVisible(.cpu, false)

        XCTAssertEqual(defaults.string(forKey: "displayFormat"), "Compact")
        XCTAssertEqual(defaults.double(forKey: "refreshInterval"), 10)
        XCTAssertEqual(defaults.string(forKey: "temperatureUnit"), "Fahrenheit")
        XCTAssertEqual(defaults.object(forKey: "showBattery") as? Bool, true)
        XCTAssertEqual(defaults.object(forKey: "showCPU") as? Bool, false)
        XCTAssertNil(defaults.object(forKey: "showUptime"), "an untouched metric keeps following the default")

        let reloaded = UserPreferencesManager(defaults: defaults)
        XCTAssertEqual(reloaded.displayFormat, .compact)
        XCTAssertEqual(reloaded.refreshInterval, .tenSeconds)
        XCTAssertEqual(reloaded.temperatureUnit, .fahrenheit)
        XCTAssertEqual(reloaded.orderedVisibleMetrics, [.memory, .disk, .battery])
    }

    func testMenuBarStylePersists() {
        let preferences = UserPreferencesManager(defaults: defaults)
        preferences.highlightsHighValues = false
        preferences.showsMicroBars = true

        XCTAssertEqual(defaults.object(forKey: "highlightHighValues") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "showMicroBars") as? Bool, true)

        let reloaded = UserPreferencesManager(defaults: defaults)
        XCTAssertFalse(reloaded.highlightsHighValues)
        XCTAssertTrue(reloaded.showsMicroBars)
    }

    func testMenuBarStyleReadsStoredValues() {
        defaults.set(false, forKey: "highlightHighValues")
        defaults.set(true, forKey: "showMicroBars")

        let preferences = UserPreferencesManager(defaults: defaults)

        XCTAssertFalse(preferences.highlightsHighValues)
        XCTAssertTrue(preferences.showsMicroBars)
    }

    func testLastVisibleMetricCannotBeHidden() {
        let preferences = UserPreferencesManager(defaults: defaults)
        XCTAssertTrue(preferences.setVisible(.cpu, false))
        XCTAssertTrue(preferences.setVisible(.memory, false))

        XCTAssertFalse(preferences.setVisible(.disk, false))
        XCTAssertEqual(preferences.orderedVisibleMetrics, [.disk])
        XCTAssertNil(defaults.object(forKey: "showDisk"))
    }

    func testEveryMetricHiddenOnDiskFallsBackToCPU() {
        MetricKind.allCases.forEach { defaults.set(false, forKey: $0.defaultsKey) }

        XCTAssertEqual(UserPreferencesManager(defaults: defaults).orderedVisibleMetrics, [.cpu])
    }

    func testUnknownStoredIntervalFallsBackToTwoSeconds() {
        defaults.set(3.0, forKey: "refreshInterval")

        XCTAssertEqual(UserPreferencesManager(defaults: defaults).refreshInterval, .twoSeconds)
    }

    /// The test host is a dev build, which must never hand macOS a DerivedData path to launch at login.
    func testDevBuildNeverRegistersALoginItem() {
        let preferences = UserPreferencesManager(defaults: defaults)
        let settled = expectation(description: "login item state refreshed")

        preferences.setLaunchAtLogin(true)
        DispatchQueue.main.async { settled.fulfill() }
        wait(for: [settled], timeout: 1)

        XCTAssertTrue(preferences.wantsLaunchAtLogin)
        XCTAssertFalse(preferences.launchAtLogin)
        XCTAssertFalse(LoginItem.isEnabled)
    }
}
