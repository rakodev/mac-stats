import SwiftUI

/// Everything the popover shows, as a plain value.
struct PopoverContent {
    var stats: SystemStats
    var temperatureUnit: TemperatureUnit
}

struct PopoverActions {
    var openSettings: () -> Void = {}
    var openActivityMonitor: (ActivityMonitor.Tab) -> Void = { _ in }
    var openProjectPage: () -> Void = {}
}

struct MenuBarPopoverView: View {
    static let width: CGFloat = 308

    /// Readings without a scale, as a 2x2 grid of pills under the metered cards.
    static let pillKinds: [MetricKind] = [.battery, .thermalPressure, .memoryPressure, .uptime]
    static let cardKinds = MetricKind.allCases.filter { !pillKinds.contains($0) }

    let content: PopoverContent
    let actions: PopoverActions

    var body: some View {
        VStack(spacing: 10) {
            PopoverHeader(mood: Mood(content.stats), actions: actions)

            VStack(spacing: 6) {
                ForEach(Self.cardKinds) { kind in
                    MetricCard(
                        row: PopoverRow(kind: kind, content: content),
                        onTap: kind.activityMonitorTab.map { tab in { actions.openActivityMonitor(tab) } }
                    )
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(Self.pillKinds) { kind in
                    MetricPill(row: PopoverRow(kind: kind, content: content))
                }
            }
        }
        .padding(12)
        .frame(width: Self.width)
        .fontDesign(.rounded)
    }
}

/// One reading, worked out from the stats so the views only lay it out.
struct PopoverRow {
    let kind: MetricKind
    var symbolName: String
    var value: String
    var detail: String?
    /// Draws a meter when set, from 0 to 1.
    var fraction: Double?
    var level: MetricLevel
    var isAvailable = true

    init(kind: MetricKind, content: PopoverContent) {
        let stats = content.stats
        self.kind = kind
        symbolName = stats.symbolName(for: kind)
        level = stats.level(of: kind)
        fraction = stats.fraction(of: kind)

        switch kind {
        case .cpu:
            value = Self.percent(stats.cpuUsage)

        case .memory:
            value = Self.percent(stats.memoryUsage.percentage)
            detail = "\(stats.memoryUsage.formattedUsed) / \(stats.memoryUsage.formattedTotal)"

        case .disk:
            value = Self.percent(stats.diskUsage.percentage)
            detail = "\(stats.diskUsage.formattedUsed) / \(stats.diskUsage.formattedTotal)"

        case .temperature:
            value = stats.temperature?.formatted(unit: content.temperatureUnit) ?? "Unavailable"
            detail = stats.temperature?.sensorName
            isAvailable = stats.temperature != nil

        case .battery:
            value = stats.battery.map { Self.percent($0.percentage) } ?? "Unavailable"
            detail = stats.battery?.stateDescription
            fraction = nil
            isAvailable = stats.battery != nil

        case .thermalPressure:
            value = stats.thermalPressure.rawValue

        case .memoryPressure:
            value = stats.memoryPressure.rawValue

        case .uptime:
            value = stats.uptime.formatted
        }
    }

    /// Whole percent, as in the menu bar: a decimal flickers at every sample without saying more.
    static func percent(_ value: Double) -> String {
        guard value.isFinite else { return "--%" }
        return "\(Int(min(max(value, 0), 100).rounded()))%"
    }

    var valueColor: Color {
        guard isAvailable else { return .secondary }
        return level.color.map { Color($0) } ?? .primary
    }
}

// MARK: - Pieces

private struct PopoverHeader: View {
    let mood: Mood
    let actions: PopoverActions
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: actions.openProjectPage) {
                HStack(spacing: 9) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("MacStats")
                            .font(.system(size: 15, weight: .bold))
                        HStack(spacing: 4) {
                            Image(systemName: mood.symbolName)
                                .foregroundColor(mood.color)
                            Text(mood.text)
                                .foregroundColor(.secondary)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        // The mood symbols differ in height; fixed so the popover never resizes with the mood.
                        .frame(height: 14)
                    }
                }
                .padding(.vertical, 3)
                .padding(.leading, 3)
                .padding(.trailing, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(hovering ? Color.accentColor.opacity(0.14) : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help("Open the MacStats page on GitHub")
            .accessibilityHint("Opens the MacStats page on GitHub")

            Spacer()

            Button(action: actions.openSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(.cardFill)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
    }
}

private struct MetricCard: View {
    let row: PopoverRow
    let onTap: (() -> Void)?
    @State private var hovering = false

    private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        if let onTap {
            Button(action: onTap) { card }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .help("Opens Activity Monitor")
                .accessibilityHint("Opens Activity Monitor")
        } else {
            card
        }
    }

    private var card: some View {
        HStack(spacing: 10) {
            MetricChip(symbolName: row.symbolName, color: row.kind.color, size: 30)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.kind.title)
                        .font(.system(size: 13, weight: .semibold))
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    if let detail = row.detail {
                        Text(detail)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    Text(row.value)
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(row.valueColor)
                        .layoutPriority(2)
                }
                .lineLimit(1)
                // Kept when there is no reading, so every card is the same height.
                Meter(fraction: row.fraction ?? 0, color: row.level.color ?? row.kind.color)
                    .opacity(row.fraction == nil ? 0 : 1)
            }

            // Also on cards that open nothing, so every value lines up in one column.
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(hovering ? .secondary : Color(nsColor: .tertiaryLabelColor))
                .opacity(onTap == nil ? 0 : 1)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(shape.fill(hovering ? Color.accentColor.opacity(0.14) : Color(.cardFill)))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}

private struct MetricPill: View {
    let row: PopoverRow

    var body: some View {
        HStack(spacing: 6) {
            MetricChip(symbolName: row.symbolName, color: row.kind.color, size: 22)

            VStack(alignment: .leading, spacing: 0) {
                Text(row.kind.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        value
                        if let detail = row.detail {
                            Text(detail)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }
                    value
                }
            }
            .lineLimit(1)
            .frame(height: 30)

            Spacer(minLength: 0)
        }
        .padding(.leading, 7)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Capsule(style: .continuous).fill(Color(.cardFill)))
        .accessibilityElement(children: .combine)
    }

    private var value: some View {
        Text(row.value)
            .font(.system(size: 13, weight: .bold))
            .monospacedDigit()
            .foregroundColor(row.valueColor)
    }
}

#if DEBUG
#Preview("Popover at 0%, no sensors") {
    MenuBarPopoverView(content: .fixture(percent: 0), actions: PopoverActions())
}

#Preview("Popover at 50%") {
    MenuBarPopoverView(content: .fixture(percent: 50), actions: PopoverActions())
}

#Preview("Popover at 95%, Fahrenheit") {
    MenuBarPopoverView(content: .fixture(percent: 95, unit: .fahrenheit), actions: PopoverActions())
}
#endif
