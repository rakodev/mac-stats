import Foundation

/// One core's cumulative `PROCESSOR_CPU_LOAD_INFO` counters, at 100 Hz. They are 32-bit and wrap.
struct CoreTicks: Equatable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32
}

enum CPULoad {
    /// Busy share of all cores' ticks since `previous`, 0...100. 0 for the first sample; nil means skip
    /// this sample and keep showing the last value.
    static func usage(previous: [CoreTicks]?, current: [CoreTicks]) -> Double? {
        guard let previous else { return 0 }
        guard !current.isEmpty, previous.count == current.count else { return nil }

        var busy: UInt64 = 0
        var total: UInt64 = 0
        for (old, new) in zip(previous, current) {
            let user = new.user &- old.user
            let system = new.system &- old.system
            let nice = new.nice &- old.nice
            let idle = new.idle &- old.idle
            // Past half the counter range the counter went backwards; 2^31 ticks is 248 days of one core.
            guard max(user, system, nice, idle) < 1 << 31 else { return nil }
            let coreBusy = UInt64(user) + UInt64(system) + UInt64(nice)
            busy += coreBusy
            total += coreBusy + UInt64(idle)
        }

        guard total > 0 else { return nil }
        return min(100, Double(busy) / Double(total) * 100)
    }
}

extension MemoryUsage {
    /// Activity Monitor's Memory Used: app memory (internal - purgeable) + wired + compressed, in bytes.
    static func memoryUsedBytes(internalPages: UInt64, purgeablePages: UInt64, wiredPages: UInt64,
                                compressedPages: UInt64, pageSize: UInt64) -> UInt64 {
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        return (appPages + wiredPages + compressedPages) * pageSize
    }

    init(used: UInt64, total: UInt64) {
        self.init(used: used, total: total, percentage: clampedPercentage(used, of: total))
    }
}

extension DiskUsage {
    init(total: UInt64, available: UInt64) {
        let used = total > available ? total - available : 0
        self.init(used: used, total: total, percentage: clampedPercentage(used, of: total))
    }
}

private func clampedPercentage(_ part: UInt64, of whole: UInt64) -> Double {
    guard whole > 0 else { return 0 }
    return min(100, Double(part) / Double(whole) * 100)
}

extension MemoryPressureLevel {
    /// `kern.memorystatus_vm_pressure_level` reports the dispatch values: 1 normal, 2 warning, 4 critical.
    init(kernelLevel: Int32) {
        switch kernelLevel {
        case 4...: self = .critical
        case 2...: self = .warning
        default: self = .normal
        }
    }
}

extension UptimeInfo {
    /// Time since boot, as `uptime` reports it, from `kern.boottime`.
    init(bootTime: timeval, now: Date) {
        let boot = TimeInterval(bootTime.tv_sec) + TimeInterval(bootTime.tv_usec) / 1_000_000
        self.init(seconds: max(0, now.timeIntervalSince1970 - boot))
    }
}
