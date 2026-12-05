import Foundation
import IOKit
import IOKit.hid
import IOKit.ps
import os

// MARK: - System Statistics Models
struct SystemStats {
    var cpuUsage: Double
    var memoryUsage: MemoryUsage
    var diskUsage: DiskUsage
    var temperature: TemperatureReading?
    var battery: BatteryStatus?
    var thermalPressure: ThermalPressureLevel
    var memoryPressure: MemoryPressureLevel
    var uptime: UptimeInfo
}

struct MemoryUsage {
    /// Activity Monitor's Memory Used, in bytes.
    let used: UInt64
    let total: UInt64
    let percentage: Double
}

struct DiskUsage {
    /// Total minus Finder's available figure, which counts purgeable space as free.
    let used: UInt64
    let total: UInt64
    let percentage: Double
}

struct TemperatureReading {
    let celsius: Double
    let sensorName: String
}

struct BatteryStatus {
    let percentage: Double
    let isCharging: Bool
    let isCharged: Bool
    let isPluggedIn: Bool

    var stateDescription: String {
        if isCharged { return "Charged" }
        if isCharging { return "Charging" }
        return isPluggedIn ? "Plugged In" : "On Battery"
    }
}

enum ThermalPressureLevel: String {
    case nominal = "Nominal"
    case fair = "Fair"
    case serious = "Serious"
    case critical = "Critical"
    case unknown = "Unknown"

    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .unknown
        }
    }

    var shortValue: String {
        switch self {
        case .nominal: return "OK"
        case .fair: return "Fair"
        case .serious: return "Hot"
        case .critical: return "Crit"
        case .unknown: return "--"
        }
    }
}

enum MemoryPressureLevel: String {
    case normal = "Normal"
    case warning = "Warning"
    case critical = "Critical"

    var shortValue: String {
        switch self {
        case .normal: return "OK"
        case .warning: return "Warn"
        case .critical: return "Crit"
        }
    }
}

/// Time since boot.
struct UptimeInfo {
    let seconds: TimeInterval

    var shortValue: String {
        let totalMinutes = Int(seconds / 60)
        let hours = totalMinutes / 60
        let days = hours / 24

        if days > 0 { return "\(days)d" }
        if hours > 0 { return "\(hours)h" }
        return "\(max(1, totalMinutes))m"
    }

    var formatted: String {
        let totalMinutes = Int(seconds / 60)
        let minutes = totalMinutes % 60
        let hours = (totalMinutes / 60) % 24
        let days = totalMinutes / 1_440

        if days > 0 {
            return "\(days)d \(hours)h"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(max(1, minutes))m"
    }
}

/// The optional, comparatively costly readings the UI currently needs: each is
/// (shown in the menu bar || popover open). CPU, memory, disk, pressures and uptime are always read.
struct SamplingNeeds: Equatable {
    var temperature: Bool
    var battery: Bool

    static let all = SamplingNeeds(temperature: true, battery: true)
}

// MARK: - System Monitor Class
/// Main thread only. Samples on a private serial queue and publishes each result on main, in order.
class SystemMonitor: ObservableObject {
    @Published var currentStats: SystemStats

    private static let minimumSampleSpacing: TimeInterval = 1

    private var timer: Timer?
    private var refreshInterval: TimeInterval = 2.0
    private var samplingNeeds = SamplingNeeds.all
    private var lastFullSampleTime: TimeInterval?
    private let samplingQueue = DispatchQueue(label: "com.macstats.sampling", qos: .utility)
    private let sampler: Sampler

    init() {
        let initialStats = SystemStats(
            cpuUsage: 0.0,
            memoryUsage: MemoryUsage(used: 0, total: 0, percentage: 0.0),
            diskUsage: DiskUsage(used: 0, total: 0, percentage: 0.0),
            temperature: nil,
            battery: nil,
            thermalPressure: .unknown,
            memoryPressure: .normal,
            uptime: Sampler.readUptime() ?? UptimeInfo(seconds: 0)
        )
        currentStats = initialStats
        sampler = Sampler(initialStats: initialStats)
        startMonitoring()
    }

    deinit {
        timer?.invalidate()
    }

    func startMonitoring() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.sampleAll()
        }
        timer.tolerance = refreshInterval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastFullSampleTime, now - last < Self.minimumSampleSpacing { return }
        sampleAll()
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    /// Readings that turn on are read at once; readings that are off are skipped on ticks and keep
    /// their last value.
    func updateSamplingNeeds(_ needs: SamplingNeeds) {
        guard needs != samplingNeeds else { return }
        let readTemperature = needs.temperature && !samplingNeeds.temperature
        let readBattery = needs.battery && !samplingNeeds.battery
        samplingNeeds = needs

        samplingQueue.async { [weak self, sampler] in
            sampler.needs = needs
            guard readTemperature || readBattery else { return }
            let stats = sampler.refresh(temperature: readTemperature, battery: readBattery)
            DispatchQueue.main.async { self?.currentStats = stats }
        }
    }

    func updateRefreshInterval(_ interval: TimeInterval) {
        let interval = max(Self.minimumSampleSpacing, interval)
        guard interval != refreshInterval else { return }
        refreshInterval = interval
        guard timer != nil else { return }
        stopMonitoring()
        startMonitoring()
    }

    private func sampleAll() {
        lastFullSampleTime = ProcessInfo.processInfo.systemUptime
        samplingQueue.async { [weak self, sampler] in
            let stats = sampler.sampleAll()
            DispatchQueue.main.async { self?.currentStats = stats }
        }
    }
}

// MARK: - Sampler
/// Used only on the monitor's sampling queue. Holds the last published stats so a skipped or
/// failed reading keeps its previous value.
private final class Sampler {
    var needs = SamplingNeeds.all

    private var stats: SystemStats
    private var previousCPUTicks: [CoreTicks]?
    private var lastDiskReadTime: TimeInterval?
    // Finder's free-space figure costs about 11 ms of CPU per read; the plain free figure costs 0.01 ms.
    private static let diskReadSpacing: TimeInterval = 60
    private let host = mach_host_self()
    private let pageSize = UInt64(vm_kernel_page_size)
    private let physicalMemory = ProcessInfo.processInfo.physicalMemory
    private let temperatureReader = TemperatureReader()
    private var reportedFailures = Set<String>()
    private static let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "Sampling")

    init(initialStats: SystemStats) {
        stats = initialStats
    }

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    func sampleAll() -> SystemStats {
        if let cpuUsage = readCPUUsage() { stats.cpuUsage = cpuUsage }
        if let memoryUsage = readMemoryUsage() { stats.memoryUsage = memoryUsage }
        let now = ProcessInfo.processInfo.systemUptime
        if lastDiskReadTime.map({ now - $0 >= Self.diskReadSpacing }) ?? true, let diskUsage = readDiskUsage() {
            stats.diskUsage = diskUsage
            lastDiskReadTime = now
        }
        if needs.temperature { stats.temperature = temperatureReader.cpuTemperature() }
        if needs.battery { stats.battery = Self.readBattery() }
        stats.thermalPressure = ThermalPressureLevel(ProcessInfo.processInfo.thermalState)
        if let memoryPressure = readMemoryPressure() { stats.memoryPressure = memoryPressure }
        if let uptime = Self.readUptime() { stats.uptime = uptime }
        return stats
    }

    func refresh(temperature: Bool, battery: Bool) -> SystemStats {
        if temperature { stats.temperature = temperatureReader.cpuTemperature() }
        if battery { stats.battery = Self.readBattery() }
        return stats
    }

    private func reportFailure(_ reading: String, _ detail: String) {
        guard reportedFailures.insert(reading).inserted else { return }
        Self.logger.error("Reading \(reading, privacy: .public) failed: \(detail, privacy: .public)")
    }

    // MARK: CPU
    private func readCPUUsage() -> Double? {
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0
        var cpuCount: natural_t = 0

        let result = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &cpuInfo, &cpuInfoCount)
        guard result == KERN_SUCCESS, let cpuInfo else {
            reportFailure("cpu", "host_processor_info returned \(result)")
            return nil
        }
        defer {
            let bytes = vm_size_t(cpuInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), bytes)
        }

        let stateCount = Int(CPU_STATE_MAX)
        let ticks = (0..<Int(cpuCount)).map { core -> CoreTicks in
            let load = cpuInfo.advanced(by: core * stateCount)
            return CoreTicks(
                user: UInt32(bitPattern: load[Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: load[Int(CPU_STATE_SYSTEM)]),
                idle: UInt32(bitPattern: load[Int(CPU_STATE_IDLE)]),
                nice: UInt32(bitPattern: load[Int(CPU_STATE_NICE)])
            )
        }

        let usage = CPULoad.usage(previous: previousCPUTicks, current: ticks)
        previousCPUTicks = ticks
        return usage
    }

    // MARK: Memory
    private func readMemoryUsage() -> MemoryUsage? {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            reportFailure("memory", "host_statistics64 returned \(result)")
            return nil
        }

        let used = MemoryUsage.memoryUsedBytes(
            internalPages: UInt64(vmStats.internal_page_count),
            purgeablePages: UInt64(vmStats.purgeable_count),
            wiredPages: UInt64(vmStats.wire_count),
            compressedPages: UInt64(vmStats.compressor_page_count),
            pageSize: pageSize
        )
        return MemoryUsage(used: used, total: physicalMemory)
    }

    private func readMemoryPressure() -> MemoryPressureLevel? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            reportFailure("memory pressure", String(cString: strerror(errno)))
            return nil
        }
        return MemoryPressureLevel(kernelLevel: level)
    }

    // MARK: Disk
    private func readDiskUsage() -> DiskUsage? {
        do {
            // A fresh URL each time: resource values are cached on the URL instance.
            let values = try URL(fileURLWithPath: "/").resourceValues(forKeys: [
                .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey
            ])
            guard let total = values.volumeTotalCapacity,
                  let available = values.volumeAvailableCapacityForImportantUsage else {
                reportFailure("disk", "volume capacity unavailable")
                return nil
            }
            return DiskUsage(total: UInt64(max(0, total)), available: UInt64(max(0, available)))
        } catch {
            reportFailure("disk", error.localizedDescription)
            return nil
        }
    }

    // MARK: Uptime
    static func readUptime() -> UptimeInfo? {
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, u_int(mib.count), &bootTime, &size, nil, 0) == 0, bootTime.tv_sec > 0 else {
            return nil
        }
        return UptimeInfo(bootTime: bootTime, now: Date())
    }

    // MARK: Battery
    private static func readBattery() -> BatteryStatus? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  let type = description[kIOPSTypeKey as String] as? String,
                  type == kIOPSInternalBatteryType else {
                continue
            }

            let currentCapacity = (description[kIOPSCurrentCapacityKey as String] as? NSNumber)?.doubleValue ?? 0
            let maxCapacity = (description[kIOPSMaxCapacityKey as String] as? NSNumber)?.doubleValue ?? 0
            guard maxCapacity > 0 else { return nil }

            let powerState = description[kIOPSPowerSourceStateKey as String] as? String
            let percentage = (currentCapacity / maxCapacity) * 100.0
            let isCharging = (description[kIOPSIsChargingKey as String] as? Bool) ?? false
            let isCharged = (description[kIOPSIsChargedKey as String] as? Bool) ?? false
            let isPluggedIn = powerState == kIOPSACPowerValue

            return BatteryStatus(
                percentage: max(0, min(100, percentage)),
                isCharging: isCharging,
                isCharged: isCharged,
                isPluggedIn: isPluggedIn
            )
        }

        return nil
    }
}

// MARK: - Utility Extensions
private extension ByteCountFormatter {
    /// Locale-aware, and "0 KB" rather than the default "Zero KB".
    static func sizes(_ style: CountStyle) -> ByteCountFormatter {
        let formatter = ByteCountFormatter()
        formatter.countStyle = style
        formatter.allowsNonnumericFormatting = false
        return formatter
    }
}

/// Binary units, as Activity Monitor shows memory.
extension MemoryUsage {
    private static let formatter = ByteCountFormatter.sizes(.memory)
    var formattedUsed: String { Self.formatter.string(fromByteCount: Int64(clamping: used)) }
    var formattedTotal: String { Self.formatter.string(fromByteCount: Int64(clamping: total)) }
}

/// Decimal units, as Finder shows disk sizes.
extension DiskUsage {
    private static let formatter = ByteCountFormatter.sizes(.file)
    var usedGB: Double { Double(used) / 1_000_000_000 }
    var totalGB: Double { Double(total) / 1_000_000_000 }
    var formattedUsed: String { Self.formatter.string(fromByteCount: Int64(clamping: used)) }
    var formattedTotal: String { Self.formatter.string(fromByteCount: Int64(clamping: total)) }
}

extension TemperatureReading {
    func formatted(unit: TemperatureUnit) -> String { unit.formatted(celsius: celsius) }
}

// MARK: - Temperature Readers
private final class TemperatureReader {
    private let appleSiliconReader = AppleSiliconTemperatureReader()
    private let smcReader = SMCTemperatureReader()

    func cpuTemperature() -> TemperatureReading? {
        appleSiliconReader.cpuTemperature() ?? smcReader.cpuTemperature()
    }
}

private typealias IOHIDEventRef = CFTypeRef
private typealias IOHIDEventSystemClientRef = CFTypeRef

@_silgen_name("IOHIDEventSystemClientCreate")
private func HIDEventSystemClientCreate(_ allocator: CFAllocator?) -> IOHIDEventSystemClientRef

@_silgen_name("IOHIDEventSystemClientSetMatching")
private func HIDEventSystemClientSetMatching(_ client: IOHIDEventSystemClientRef, _ matching: CFDictionary)

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func HIDEventSystemClientCopyServices(_ client: IOHIDEventSystemClientRef) -> CFArray?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func HIDServiceClientCopyEvent(_ service: IOHIDServiceClient, _ type: Int64, _ options: Int32, _ timestamp: UInt64) -> IOHIDEventRef?

@_silgen_name("IOHIDEventGetFloatValue")
private func HIDEventGetFloatValue(_ event: IOHIDEventRef, _ field: Int32) -> Double

private final class AppleSiliconTemperatureReader {
    private let temperatureEventType: Int64 = 15
    private let temperatureUsagePage = 0xff00
    private let temperatureUsage = 5
    private lazy var eventSystemClient: IOHIDEventSystemClientRef = HIDEventSystemClientCreate(kCFAllocatorDefault)
    private var services: [IOHIDServiceClient]?

    func cpuTemperature() -> TemperatureReading? {
        let dieReadings = temperatureServices().compactMap { service -> Double? in
            guard let product = IOHIDServiceClientCopyProperty(service, kIOHIDProductKey as CFString) as? String,
                  product.hasPrefix("PMU tdie"),
                  let event = HIDServiceClientCopyEvent(service, temperatureEventType, 0, 0) else {
                return nil
            }

            let celsius = HIDEventGetFloatValue(event, Int32(temperatureEventType << 16))
            guard celsius > 0, celsius < 130 else { return nil }
            return celsius
        }

        guard let hottestDie = dieReadings.max() else { return nil }
        return TemperatureReading(celsius: hottestDie, sensorName: "CPU Die")
    }

    private func temperatureServices() -> [IOHIDServiceClient] {
        if let services { return services }

        let matching: [String: Any] = [
            kIOHIDPrimaryUsagePageKey: temperatureUsagePage,
            kIOHIDPrimaryUsageKey: temperatureUsage
        ]
        HIDEventSystemClientSetMatching(eventSystemClient, matching as CFDictionary)

        let matchedServices = (HIDEventSystemClientCopyServices(eventSystemClient) as? [IOHIDServiceClient]) ?? []
        services = matchedServices
        return matchedServices
    }
}

// MARK: - SMC Temperature Reader
final class SMCTemperatureReader {
    private struct SMCVersion {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct SMCPowerLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct SMCKeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    private struct SMCBytes {
        var byte0: UInt8 = 0
        var byte1: UInt8 = 0
        var byte2: UInt8 = 0
        var byte3: UInt8 = 0
        var byte4: UInt8 = 0
        var byte5: UInt8 = 0
        var byte6: UInt8 = 0
        var byte7: UInt8 = 0
        var byte8: UInt8 = 0
        var byte9: UInt8 = 0
        var byte10: UInt8 = 0
        var byte11: UInt8 = 0
        var byte12: UInt8 = 0
        var byte13: UInt8 = 0
        var byte14: UInt8 = 0
        var byte15: UInt8 = 0
        var byte16: UInt8 = 0
        var byte17: UInt8 = 0
        var byte18: UInt8 = 0
        var byte19: UInt8 = 0
        var byte20: UInt8 = 0
        var byte21: UInt8 = 0
        var byte22: UInt8 = 0
        var byte23: UInt8 = 0
        var byte24: UInt8 = 0
        var byte25: UInt8 = 0
        var byte26: UInt8 = 0
        var byte27: UInt8 = 0
        var byte28: UInt8 = 0
        var byte29: UInt8 = 0
        var byte30: UInt8 = 0
        var byte31: UInt8 = 0
    }

    private struct SMCKeyData {
        var key: UInt32 = 0
        var version = SMCVersion()
        var powerLimitData = SMCPowerLimitData()
        var keyInfo = SMCKeyInfo()
        // Swift packs the next field into SMCKeyInfo's tail padding; C does not, and AppleSMC rejects any size but 80.
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes = SMCBytes()
    }

    private struct SMCValue {
        let dataType: String
        let bytes: [UInt8]
    }

    private let kernelIndex: UInt32 = 2
    private let readBytesCommand: UInt8 = 5
    private let readKeyInfoCommand: UInt8 = 9
    private let temperatureSensors: [(key: String, name: String)] = [
        ("TC0P", "CPU Proximity"),
        ("TC0E", "CPU Core"),
        ("TC0D", "CPU Diode"),
        ("TCXC", "CPU PECI")
    ]

    private var connection: io_connect_t = 0

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
        }
    }

    func cpuTemperature() -> TemperatureReading? {
        guard openConnection() else { return nil }

        for sensor in temperatureSensors {
            guard let value = readValue(forKey: sensor.key),
                  let celsius = Self.decodeTemperature(dataType: value.dataType, bytes: value.bytes),
                  celsius > 0,
                  celsius < 130 else {
                continue
            }

            return TemperatureReading(celsius: celsius, sensorName: sensor.name)
        }

        return nil
    }

    private func openConnection() -> Bool {
        if connection != 0 { return true }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        return IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS
    }

    private func readValue(forKey key: String) -> SMCValue? {
        guard let keyInfo = readKeyInfo(forKey: key), keyInfo.dataSize <= 32 else { return nil }

        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCharCode(key)
        input.keyInfo = keyInfo
        input.data8 = readBytesCommand

        guard callSMC(input: &input, output: &output) == KERN_SUCCESS,
              output.result == 0 else {
            return nil
        }

        let dataSize = Int(keyInfo.dataSize)
        let data = withUnsafeBytes(of: output.bytes) { rawBuffer in
            Array(rawBuffer.prefix(dataSize))
        }

        return SMCValue(dataType: fourCharString(keyInfo.dataType), bytes: data)
    }

    private func readKeyInfo(forKey key: String) -> SMCKeyInfo? {
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCharCode(key)
        input.data8 = readKeyInfoCommand

        guard callSMC(input: &input, output: &output) == KERN_SUCCESS,
              output.result == 0 else {
            return nil
        }

        return output.keyInfo
    }

    private func callSMC(input: inout SMCKeyData, output: inout SMCKeyData) -> kern_return_t {
        let inputSize = MemoryLayout<SMCKeyData>.stride
        var outputSize = MemoryLayout<SMCKeyData>.stride

        return withUnsafePointer(to: &input) { inputPointer in
            withUnsafeMutablePointer(to: &output) { outputPointer in
                IOConnectCallStructMethod(
                    connection,
                    kernelIndex,
                    UnsafeRawPointer(inputPointer),
                    inputSize,
                    UnsafeMutableRawPointer(outputPointer),
                    &outputSize
                )
            }
        }
    }

    /// `sp78` is big-endian fixed point; `flt ` is a little-endian Float.
    static func decodeTemperature(dataType: String, bytes: [UInt8]) -> Double? {
        switch dataType {
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            let rawValue = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
            return Double(Int16(bitPattern: rawValue)) / 256.0
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let rawValue = UInt32(bytes[3]) << 24 |
                UInt32(bytes[2]) << 16 |
                UInt32(bytes[1]) << 8 |
                UInt32(bytes[0])
            return Double(Float(bitPattern: rawValue))
        default:
            return nil
        }
    }

    private func fourCharCode(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in string.utf8.prefix(4) {
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    private func fourCharString(_ code: UInt32) -> String {
        let bytes = [
            UInt8((code >> 24) & 0xff),
            UInt8((code >> 16) & 0xff),
            UInt8((code >> 8) & 0xff),
            UInt8(code & 0xff)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }
}