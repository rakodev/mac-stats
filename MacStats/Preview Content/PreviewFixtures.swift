#if DEBUG
import Foundation

/// Synthetic readings for `#Preview`s and the snapshot tests.
extension SystemStats {
    /// Every percentage at `percent`. At 0 the temperature sensor and battery read as missing, as on a
    /// desktop Mac.
    static func fixture(percent: Double) -> SystemStats {
        let gib: UInt64 = 1 << 30
        let memoryTotal = 16 * gib
        let diskTotal = 1_000 * gib
        let level = percent >= 100 ? 2 : (percent >= 50 ? 1 : 0)
        let uptimes: [TimeInterval] = [5 * 60, 3 * 3_600 + 20 * 60, 12 * 86_400 + 5 * 3_600]
        let battery = BatteryStatus(percentage: percent, isCharging: false, isCharged: percent >= 100, isPluggedIn: percent >= 100)

        return SystemStats(
            cpuUsage: percent,
            memoryUsage: MemoryUsage(used: memoryTotal / 100 * UInt64(percent), total: memoryTotal, percentage: percent),
            diskUsage: DiskUsage(used: diskTotal / 100 * UInt64(percent), total: diskTotal, percentage: percent),
            temperature: percent == 0 ? nil : TemperatureReading(celsius: percent, sensorName: "CPU Die"),
            battery: percent == 0 ? nil : battery,
            thermalPressure: [ThermalPressureLevel.nominal, .fair, .critical][level],
            memoryPressure: [MemoryPressureLevel.normal, .warning, .critical][level],
            uptime: UptimeInfo(seconds: uptimes[level])
        )
    }
}

extension PopoverContent {
    static func fixture(percent: Double, unit: TemperatureUnit = .celsius) -> PopoverContent {
        PopoverContent(stats: .fixture(percent: percent), temperatureUnit: unit)
    }
}
#endif
