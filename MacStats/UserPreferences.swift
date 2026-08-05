import Foundation
import Combine
import Cocoa
import ServiceManagement

// MARK: - User Preferences Manager
class UserPreferencesManager: ObservableObject {
    static let shared = UserPreferencesManager()
    
    @Published var displayFormat: DisplayFormat {
        didSet {
            UserDefaults.standard.set(displayFormat.rawValue, forKey: "displayFormat")
        }
    }
    
    @Published var refreshInterval: Double {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: "refreshInterval")
        }
    }

    @Published var temperatureUnit: TemperatureUnit {
        didSet {
            UserDefaults.standard.set(temperatureUnit.rawValue, forKey: "temperatureUnit")
        }
    }
    
    @Published var launchAtLogin: Bool {
        didSet {
            UserDefaults.standard.set(launchAtLogin, forKey: "launchAtLogin")
            updateLaunchAtLogin()
        }
    }
    
    @Published var showInDock: Bool {
        didSet {
            UserDefaults.standard.set(showInDock, forKey: "showInDock")
            updateDockVisibility()
        }
    }
    
    // Visibility toggles for individual metrics
    @Published var showCPU: Bool {
        didSet { UserDefaults.standard.set(showCPU, forKey: "showCPU") }
    }
    @Published var showMemory: Bool {
        didSet { UserDefaults.standard.set(showMemory, forKey: "showMemory") }
    }
    @Published var showDisk: Bool {
        didSet { UserDefaults.standard.set(showDisk, forKey: "showDisk") }
    }
    @Published var showTemperature: Bool {
        didSet { UserDefaults.standard.set(showTemperature, forKey: "showTemperature") }
    }
    @Published var showBattery: Bool {
        didSet { UserDefaults.standard.set(showBattery, forKey: "showBattery") }
    }
    @Published var showThermalPressure: Bool {
        didSet { UserDefaults.standard.set(showThermalPressure, forKey: "showThermalPressure") }
    }
    @Published var showMemoryPressure: Bool {
        didSet { UserDefaults.standard.set(showMemoryPressure, forKey: "showMemoryPressure") }
    }
    @Published var showUptime: Bool {
        didSet { UserDefaults.standard.set(showUptime, forKey: "showUptime") }
    }
    
    private init() {
        // Load saved preferences or use defaults
        if let savedFormat = UserDefaults.standard.string(forKey: "displayFormat"),
           let format = DisplayFormat(rawValue: savedFormat) {
            self.displayFormat = format
        } else {
            self.displayFormat = .vertical
            UserDefaults.standard.set(DisplayFormat.vertical.rawValue, forKey: "displayFormat")
        }
        
        let savedInterval = UserDefaults.standard.double(forKey: "refreshInterval")
        self.refreshInterval = savedInterval > 0 ? savedInterval : 2.0

        if let savedUnit = UserDefaults.standard.string(forKey: "temperatureUnit"),
           let unit = TemperatureUnit(rawValue: savedUnit) {
            self.temperatureUnit = unit
        } else {
            self.temperatureUnit = .celsius
            UserDefaults.standard.set(TemperatureUnit.celsius.rawValue, forKey: "temperatureUnit")
        }
        
        self.launchAtLogin = UserDefaults.standard.object(forKey: "launchAtLogin") as? Bool ?? true
        self.showInDock = UserDefaults.standard.bool(forKey: "showInDock")
        self.showCPU = UserDefaults.standard.object(forKey: "showCPU") as? Bool ?? true
        self.showMemory = UserDefaults.standard.object(forKey: "showMemory") as? Bool ?? true
        self.showDisk = UserDefaults.standard.object(forKey: "showDisk") as? Bool ?? true
        self.showTemperature = UserDefaults.standard.object(forKey: "showTemperature") as? Bool ?? false
        self.showBattery = UserDefaults.standard.object(forKey: "showBattery") as? Bool ?? false
        self.showThermalPressure = UserDefaults.standard.object(forKey: "showThermalPressure") as? Bool ?? false
        self.showMemoryPressure = UserDefaults.standard.object(forKey: "showMemoryPressure") as? Bool ?? false
        self.showUptime = UserDefaults.standard.object(forKey: "showUptime") as? Bool ?? false
    }
    
    private func updateLaunchAtLogin() {
        // `SMAppService.mainApp` registers whichever bundle is running, so a dev build would ask
        // macOS to launch a DerivedData build product at every login. The preference is still
        // stored, it just takes effect for the installed app. See BuildInfo.
        guard !BuildInfo.isDevBuild else {
            print("Skipping login item update for a dev build (\(BuildInfo.bundleIdentifier))")
            return
        }

        let shouldEnable = launchAtLogin
        DispatchQueue.global(qos: .utility).async {
            do {
                if shouldEnable {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                print("Failed to update login item: \(error.localizedDescription)")
            }
        }
    }
    
    private func updateDockVisibility() {
        DispatchQueue.main.async {
            if self.showInDock {
                NSApp.setActivationPolicy(.regular)
            } else {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
    
    func resetToDefaults() {
        displayFormat = .compact
        refreshInterval = 2.0
        temperatureUnit = .celsius
        launchAtLogin = true
        showInDock = false
        showCPU = true
        showMemory = true
        showDisk = true
        showTemperature = false
        showBattery = false
        showThermalPressure = false
        showMemoryPressure = false
        showUptime = false
    }
}

// MARK: - Theme Manager
class ThemeManager: ObservableObject {
    static let shared = ThemeManager()
    
    @Published var currentTheme: Theme = .system
    
    private init() {
        if let savedTheme = UserDefaults.standard.string(forKey: "theme"),
           let theme = Theme(rawValue: savedTheme) {
            self.currentTheme = theme
        }
    }
    
    func setTheme(_ theme: Theme) {
        currentTheme = theme
        UserDefaults.standard.set(theme.rawValue, forKey: "theme")
        applyTheme()
    }
    
    private func applyTheme() {
        switch currentTheme {
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case .system:
            NSApp.appearance = nil
        }
    }
}

enum Theme: String, CaseIterable {
    case light = "Light"
    case dark = "Dark"
    case system = "System"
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
}