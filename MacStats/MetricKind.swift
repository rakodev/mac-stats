import Foundation

/// The metrics MacStats can show, in menu bar order. Preferences, the status item, the popover and
/// Settings all iterate this, so adding a metric starts here.
enum MetricKind: String, CaseIterable, Identifiable {
    case cpu
    case memory
    case disk
    case temperature
    case battery
    case thermalPressure
    case memoryPressure
    case uptime

    var id: Self { self }

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .disk: return "Disk"
        case .temperature: return "Temperature"
        case .battery: return "Battery"
        case .thermalPressure: return "Thermal Pressure"
        case .memoryPressure: return "Memory Pressure"
        case .uptime: return "Uptime"
        }
    }

    /// Drawn above the value in the vertical format, so at most three characters.
    var shortLabel: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "MEM"
        case .disk: return "SSD"
        case .temperature: return "TMP"
        case .battery: return "BAT"
        case .thermalPressure: return "THM"
        case .memoryPressure: return "PRS"
        case .uptime: return "UP"
        }
    }

    var symbolName: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .temperature: return "thermometer.medium"
        case .battery: return "battery.100"
        case .thermalPressure: return "gauge.with.dots.needle.67percent"
        case .memoryPressure: return "rectangle.compress.vertical"
        case .uptime: return "clock"
        }
    }

    /// Persisted keys from before this enum existed: renaming one silently resets that user setting.
    var defaultsKey: String {
        switch self {
        case .cpu: return "showCPU"
        case .memory: return "showMemory"
        case .disk: return "showDisk"
        case .temperature: return "showTemperature"
        case .battery: return "showBattery"
        case .thermalPressure: return "showThermalPressure"
        case .memoryPressure: return "showMemoryPressure"
        case .uptime: return "showUptime"
        }
    }

    var isVisibleByDefault: Bool {
        switch self {
        case .cpu, .memory, .disk: return true
        case .temperature, .battery, .thermalPressure, .memoryPressure, .uptime: return false
        }
    }

    var activityMonitorTab: ActivityMonitor.Tab? {
        switch self {
        case .cpu: return .cpu
        case .memory: return .memory
        case .disk: return .disk
        case .temperature, .battery, .thermalPressure, .memoryPressure, .uptime: return nil
        }
    }
}
