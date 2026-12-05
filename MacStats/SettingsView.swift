import SwiftUI

/// Every preference, hosted in its own window by `MenuBarController`.
struct SettingsView: View {
    static let windowSize = CGSize(width: 440, height: 640)
    static let minimumSize = CGSize(width: 400, height: 420)

    /// Fixed readings for the preview, with memory high enough to show the warning colour.
    static let sampleStats = SystemStats(
        cpuUsage: 23,
        memoryUsage: MemoryUsage(used: 14_430_000_000, total: 17_179_869_184, percentage: 84),
        diskUsage: DiskUsage(used: 480_000_000_000, total: 1_000_000_000_000, percentage: 48),
        temperature: TemperatureReading(celsius: 52, sensorName: "CPU Die"),
        battery: BatteryStatus(percentage: 76, isCharging: false, isCharged: false, isPluggedIn: false),
        thermalPressure: .nominal,
        memoryPressure: .normal,
        uptime: UptimeInfo(seconds: 3 * 86_400 + 4 * 3_600)
    )

    @ObservedObject var preferences: UserPreferencesManager
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    preview
                }

                Section("Menu Bar") {
                    Picker("Format", selection: $preferences.displayFormat) {
                        ForEach(DisplayFormat.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Colour values when high", isOn: $preferences.highlightsHighValues)
                    Toggle("Show a bar under each value", isOn: $preferences.showsMicroBars)
                }

                Section {
                    ForEach(MetricKind.allCases) { kind in
                        metricToggle(kind)
                    }
                } header: {
                    Text("Metrics")
                } footer: {
                    Text(preferences.visibleMetrics.count == 1
                         ? "The last metric stays on, so there is always something to click."
                         : "Each metric adds width to the menu bar item.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("General") {
                    Picker("Refresh every", selection: $preferences.refreshInterval) {
                        ForEach(RefreshInterval.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Picker("Temperature", selection: $preferences.temperatureUnit) {
                        ForEach(TemperatureUnit.allCases, id: \.self) { Text("°\($0.symbol)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: Binding(
                        get: { preferences.launchAtLogin },
                        set: { preferences.setLaunchAtLogin($0) }
                    )) {
                        Text("Launch at login")
                        if BuildInfo.isDevBuild {
                            Text("A dev build never registers a login item: it would point macOS at a build product.")
                        }
                    }
                    .disabled(BuildInfo.isDevBuild)
                }
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)

            Divider()

            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
    }

    // MARK: - Preview

    /// The real status item view, following the settings; shrunk when it outgrows the window.
    private var preview: some View {
        let kinds = preferences.orderedVisibleMetrics
        let itemSize = CGSize(width: StatusItemView.width(for: preferences.displayFormat, kinds: kinds) + 20, height: NSStatusBar.system.thickness + 12)
        let item = MenuBarItemPreview(
            metrics: kinds.map { StatusItemView.Metric(kind: $0, stats: Self.sampleStats, unit: preferences.temperatureUnit) },
            format: preferences.displayFormat,
            highlightsHighValues: preferences.highlightsHighValues,
            showsMicroBars: preferences.showsMicroBars
        )
        .frame(width: itemSize.width - 20, height: itemSize.height - 12)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(.cardFill)))

        return VStack(spacing: 6) {
            GeometryReader { geometry in
                item
                    .scaleEffect(min(1, geometry.size.width / itemSize.width))
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(height: itemSize.height)
            Text("Menu bar preview, with sample values")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Metrics

    private func metricToggle(_ kind: MetricKind) -> some View {
        Toggle(isOn: Binding(
            get: { preferences.isVisible(kind) },
            set: { preferences.setVisible(kind, $0) }
        )) {
            Label {
                Text(kind.title)
            } icon: {
                MetricChip(symbolName: kind.symbolName, color: kind.color, size: 20)
            }
        }
        .disabled(preferences.visibleMetrics == [kind])
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Text("v\(BuildInfo.versionString)")
                .font(.caption)
                .foregroundColor(.secondary)
            BuildChannelBadge()
            Spacer()
            Button("Done", action: onDismiss)
                .keyboardShortcut(.defaultAction)
        }
        .help(BuildInfo.diagnosticSummary)
    }
}

// MARK: - Building Blocks

private struct MenuBarItemPreview: NSViewRepresentable {
    let metrics: [StatusItemView.Metric]
    let format: DisplayFormat
    let highlightsHighValues: Bool
    let showsMicroBars: Bool

    func makeNSView(context: Context) -> StatusItemView {
        StatusItemView(frame: .zero)
    }

    func updateNSView(_ view: StatusItemView, context: Context) {
        view.update(metrics: metrics, format: format, highlightsHighValues: highlightsHighValues, showsMicroBars: showsMicroBars)
    }
}

/// Tells a dev build and the installed release apart: side by side they draw identical numbers.
struct BuildChannelBadge: View {
    var body: some View {
        Text(BuildInfo.channelName)
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(BuildInfo.isDevBuild ? Color.orange.opacity(0.18) : Color.secondary.opacity(0.15))
            )
            .foregroundColor(BuildInfo.isDevBuild ? .orange : .secondary)
            .accessibilityLabel(Text("Build channel: \(BuildInfo.channelName)"))
    }
}

#if DEBUG
#Preview("Settings") {
    SettingsView(
        preferences: UserPreferencesManager(defaults: UserDefaults(suiteName: "MacStatsPreview") ?? .standard),
        onDismiss: {}
    )
}
#endif
