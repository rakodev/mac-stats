import SwiftUI

/// How alarming a reading is; above `.normal` it is drawn in the warning or critical colour.
enum MetricLevel: Int, Comparable {
    case normal
    case warning
    case critical

    static func < (lhs: MetricLevel, rhs: MetricLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    /// CPU, memory and disk.
    init(load percentage: Double) {
        switch percentage {
        case 90...: self = .critical
        case 80...: self = .warning
        default: self = .normal
        }
    }

    /// Apple silicon dies sit in the 80s under ordinary load, so the bands start higher than for loads.
    init(celsius: Double) {
        switch celsius {
        case 95...: self = .critical
        case 85...: self = .warning
        default: self = .normal
        }
    }

    /// Only a draining battery running low: a full or charging one is never a warning.
    init(battery: BatteryStatus) {
        guard !battery.isPluggedIn else {
            self = .normal
            return
        }
        switch battery.percentage {
        case ...10: self = .critical
        case ...20: self = .warning
        default: self = .normal
        }
    }

    init(_ thermal: ThermalPressureLevel) {
        switch thermal {
        case .nominal, .fair, .unknown: self = .normal
        case .serious: self = .warning
        case .critical: self = .critical
        }
    }

    init(_ pressure: MemoryPressureLevel) {
        switch pressure {
        case .normal: self = .normal
        case .warning: self = .warning
        case .critical: self = .critical
        }
    }

    /// Nil at `.normal`, where the metric keeps its own colour (popover) or the label colour (menu bar).
    var color: ColorResource? {
        switch self {
        case .normal: return nil
        case .warning: return .levelWarning
        case .critical: return .levelCritical
        }
    }
}

extension MetricKind {
    var color: ColorResource {
        switch self {
        case .cpu: return .metricCPU
        case .memory: return .metricMemory
        case .disk: return .metricDisk
        case .temperature: return .metricTemperature
        case .battery: return .metricBattery
        case .thermalPressure: return .metricThermal
        case .memoryPressure: return .metricPressure
        case .uptime: return .metricUptime
        }
    }
}

extension SystemStats {
    func level(of kind: MetricKind) -> MetricLevel {
        switch kind {
        case .cpu: return MetricLevel(load: cpuUsage)
        case .memory: return MetricLevel(load: memoryUsage.percentage)
        case .disk: return MetricLevel(load: diskUsage.percentage)
        case .temperature: return temperature.map { MetricLevel(celsius: $0.celsius) } ?? .normal
        case .battery: return battery.map(MetricLevel.init(battery:)) ?? .normal
        case .thermalPressure: return MetricLevel(thermalPressure)
        case .memoryPressure: return MetricLevel(memoryPressure)
        case .uptime: return .normal
        }
    }

    /// How full a meter or micro-bar is, 0...1; nil for a metric with no scale or no reading.
    func fraction(of kind: MetricKind) -> Double? {
        let percentage: Double?
        switch kind {
        case .cpu: percentage = cpuUsage
        case .memory: percentage = memoryUsage.percentage
        case .disk: percentage = diskUsage.percentage
        case .temperature: percentage = temperature?.celsius
        case .battery: percentage = battery?.percentage
        case .thermalPressure, .memoryPressure, .uptime: percentage = nil
        }
        guard let percentage, percentage.isFinite else { return nil }
        return min(max(percentage / 100, 0), 1)
    }

    func symbolName(for kind: MetricKind) -> String {
        switch kind {
        case .battery:
            guard let battery else { return kind.symbolName }
            if battery.isCharging { return "battery.100.bolt" }
            switch battery.percentage {
            case ..<13: return "battery.0"
            case ..<38: return "battery.25"
            case ..<63: return "battery.50"
            case ..<88: return "battery.75"
            default: return "battery.100"
            }
        case .temperature:
            guard let celsius = temperature?.celsius else { return kind.symbolName }
            if celsius < 50 { return "thermometer.low" }
            return MetricLevel(celsius: celsius) == .normal ? "thermometer.medium" : "thermometer.high"
        case .cpu, .memory, .disk, .thermalPressure, .memoryPressure, .uptime:
            return kind.symbolName
        }
    }
}

/// How the Mac is coping right now, for the popover header; a full disk or low battery is not that.
enum Mood: Equatable {
    case calm
    case warm
    case underPressure

    private static let considered: [MetricKind] = [.cpu, .memory, .temperature, .thermalPressure, .memoryPressure]

    init(_ stats: SystemStats) {
        switch Self.considered.map(stats.level(of:)).max() ?? .normal {
        case .normal: self = .calm
        case .warning: self = .warm
        case .critical: self = .underPressure
        }
    }

    var text: String {
        switch self {
        case .calm: return "All calm"
        case .warm: return "Running warm"
        case .underPressure: return "Under pressure"
        }
    }

    var symbolName: String {
        switch self {
        case .calm: return "leaf.fill"
        case .warm: return "sun.max.fill"
        case .underPressure: return "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .calm: return .accentColor
        case .warm: return Color(.levelWarning)
        case .underPressure: return Color(.levelCritical)
        }
    }
}

// MARK: - Shared views

/// A metric's symbol on a rounded pastel tile, shared by the popover and Settings.
struct MetricChip: View {
    let symbolName: String
    let color: ColorResource
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundColor(Color(.chipInk))
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .fill(Color(color).gradient)
            )
            .accessibilityHidden(true)
    }
}

/// A 6 pt capsule meter. The fill deepens towards its end so a pastel still reads on a light card.
struct Meter: View {
    let fraction: Double
    let color: ColorResource

    private let height: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(nsColor: .quaternaryLabelColor))
                Capsule()
                    .fill(Color(color))
                    .overlay(
                        Capsule().fill(LinearGradient(
                            colors: [.clear, Color(.chipInk).opacity(0.3)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                    )
                    .frame(width: fillWidth(in: geometry.size.width))
            }
        }
        .frame(height: height)
        .animation(.easeInOut(duration: 0.35), value: fraction)
        .accessibilityHidden(true)
    }

    /// Never narrower than it is tall, so a small value still draws a round dot rather than a sliver.
    private func fillWidth(in width: CGFloat) -> CGFloat {
        guard fraction > 0 else { return 0 }
        return max(height, width * min(fraction, 1))
    }
}
