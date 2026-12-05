import Foundation
import Combine
import ServiceManagement
import os

enum DisplayFormat: String, CaseIterable {
    case compact = "Compact"
    case vertical = "Vertical"

    var displayName: String { rawValue }
}

enum RefreshInterval: Double, CaseIterable {
    case oneSecond = 1.0
    case twoSeconds = 2.0
    case fiveSeconds = 5.0
    case tenSeconds = 10.0

    var displayName: String {
        switch self {
        case .oneSecond: return "1 second"
        case .twoSeconds: return "2 seconds"
        case .fiveSeconds: return "5 seconds"
        case .tenSeconds: return "10 seconds"
        }
    }
}

enum TemperatureUnit: String, CaseIterable {
    case celsius = "Celsius"
    case fahrenheit = "Fahrenheit"

    var symbol: String {
        switch self {
        case .celsius: return "C"
        case .fahrenheit: return "F"
        }
    }

    /// Readings are always sampled in Celsius.
    func value(fromCelsius celsius: Double) -> Double {
        switch self {
        case .celsius: return celsius
        case .fahrenheit: return celsius * 9 / 5 + 32
        }
    }

    /// "44 °C", rounded the way the menu bar rounds its "44°".
    func formatted(celsius: Double) -> String {
        let value = value(fromCelsius: celsius)
        guard value.isFinite else { return "-- °\(symbol)" }
        return String(format: "%.0f °%@", value.rounded(), symbol)
    }
}

/// The app's only preference store. Each value is written to `UserDefaults` when it changes, under the
/// keys earlier versions used, so an upgrade keeps the user's settings.
final class UserPreferencesManager: ObservableObject {
    static let shared = UserPreferencesManager(defaults: .standard)

    private enum Key {
        static let displayFormat = "displayFormat"
        static let refreshInterval = "refreshInterval"
        static let temperatureUnit = "temperatureUnit"
        static let launchAtLogin = "launchAtLogin"
        static let highlightsHighValues = "highlightHighValues"
        static let showsMicroBars = "showMicroBars"
    }

    private let defaults: UserDefaults

    @Published var displayFormat: DisplayFormat {
        didSet { defaults.set(displayFormat.rawValue, forKey: Key.displayFormat) }
    }

    @Published var refreshInterval: RefreshInterval {
        didSet { defaults.set(refreshInterval.rawValue, forKey: Key.refreshInterval) }
    }

    @Published var temperatureUnit: TemperatureUnit {
        didSet { defaults.set(temperatureUnit.rawValue, forKey: Key.temperatureUnit) }
    }

    /// Menu bar values turn amber or coral when high; otherwise the item stays monochrome.
    @Published var highlightsHighValues: Bool {
        didSet { defaults.set(highlightsHighValues, forKey: Key.highlightsHighValues) }
    }

    /// A thin bar under each menu bar value.
    @Published var showsMicroBars: Bool {
        didSet { defaults.set(showsMicroBars, forKey: Key.showsMicroBars) }
    }

    /// Never empty: an empty status item leaves nothing to click to get back to Settings.
    @Published private(set) var visibleMetrics: Set<MetricKind>

    /// What macOS will do at login, read from the system: the user can switch it off in System Settings.
    @Published private(set) var launchAtLogin: Bool

    init(defaults: UserDefaults) {
        self.defaults = defaults
        displayFormat = defaults.string(forKey: Key.displayFormat).flatMap(DisplayFormat.init(rawValue:)) ?? .vertical
        refreshInterval = RefreshInterval(rawValue: defaults.double(forKey: Key.refreshInterval)) ?? .twoSeconds
        temperatureUnit = defaults.string(forKey: Key.temperatureUnit).flatMap(TemperatureUnit.init(rawValue:)) ?? .celsius
        highlightsHighValues = defaults.object(forKey: Key.highlightsHighValues) as? Bool ?? true
        showsMicroBars = defaults.object(forKey: Key.showsMicroBars) as? Bool ?? false

        let visible = MetricKind.allCases.filter { defaults.object(forKey: $0.defaultsKey) as? Bool ?? $0.isVisibleByDefault }
        visibleMetrics = visible.isEmpty ? [.cpu] : Set(visible)

        launchAtLogin = LoginItem.isEnabled
    }

    /// In menu bar order.
    var orderedVisibleMetrics: [MetricKind] {
        MetricKind.allCases.filter { visibleMetrics.contains($0) }
    }

    func isVisible(_ kind: MetricKind) -> Bool {
        visibleMetrics.contains(kind)
    }

    /// Returns false, changing nothing, when asked to hide the last visible metric.
    @discardableResult
    func setVisible(_ kind: MetricKind, _ visible: Bool) -> Bool {
        guard visible || visibleMetrics != [kind] else {
            // A checkbox that already flipped itself redraws with the kept value.
            objectWillChange.send()
            return false
        }
        guard visibleMetrics.contains(kind) != visible else { return true }

        if visible {
            visibleMetrics.insert(kind)
        } else {
            visibleMetrics.remove(kind)
        }
        defaults.set(visible, forKey: kind.defaultsKey)
        return true
    }

    /// The user's last choice, on for a fresh install. Launch registers again when it is set, since an
    /// upgrade replaces the bundle the login item points at.
    var wantsLaunchAtLogin: Bool {
        defaults.object(forKey: Key.launchAtLogin) as? Bool ?? true
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.launchAtLogin)
        launchAtLogin = enabled
        LoginItem.setEnabled(enabled) { [weak self] needsApproval in
            guard let self else { return }
            refreshLaunchAtLogin()
            if needsApproval && wantsLaunchAtLogin {
                SMAppService.openSystemSettingsLoginItems()
            }
        }
    }

    func refreshLaunchAtLogin() {
        launchAtLogin = LoginItem.isEnabled
    }
}

/// `SMAppService.mainApp` registers whichever bundle is running, so a dev build never registers: its
/// DerivedData path stops existing the next time the build folder is cleaned.
enum LoginItem {
    private static let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "LoginItem")
    // Serial, so a quick on-then-off cannot land in the other order.
    private static let queue = DispatchQueue(label: "com.macstats.login-item", qos: .utility)

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Runs off the main thread, since it waits on a system daemon. `completion` runs on the main queue,
    /// told whether only System Settings can finish the job: there the user had switched the item off.
    static func setEnabled(_ enabled: Bool, completion: @escaping (_ needsApproval: Bool) -> Void = { _ in }) {
        guard !BuildInfo.isDevBuild else {
            logger.info("Not changing the login item from a dev build")
            DispatchQueue.main.async { completion(false) }
            return
        }

        queue.async {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                logger.error("Could not \(enabled ? "register" : "unregister", privacy: .public) the login item: \(error.localizedDescription, privacy: .public)")
            }
            let needsApproval = enabled && SMAppService.mainApp.status == .requiresApproval
            DispatchQueue.main.async { completion(needsApproval) }
        }
    }
}
