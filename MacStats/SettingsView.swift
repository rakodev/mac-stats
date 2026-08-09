import SwiftUI

/// Every preference the app has, hosted in its own window rather than inside the popover.
///
/// The popover used to grow a collapsible settings block under the metrics, so preferences and
/// readings competed for the same height and the popover ran off the bottom of the screen once
/// the optional metrics were on. Settings are also what the status item's right-click menu
/// promises, and that item used to put up a "not yet implemented" alert.
///
/// `MenuBarController` owns the window; this view only reads and writes preferences through it.
struct SettingsView: View {
    @ObservedObject var controller: MenuBarController
    @ObservedObject var preferences: UserPreferencesManager

    /// Closes the hosting window. The title bar's close button does the same thing.
    let onDismiss: () -> Void

    private let labelWidth: CGFloat = 80

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    displaySection
                    metricsSection
                    generalSection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(minWidth: 380, minHeight: 420)
    }

    // MARK: - Display

    private var displaySection: some View {
        SettingsSection("Display") {
            HStack {
                Text("Format:")
                    .foregroundColor(.secondary)
                    .frame(width: labelWidth, alignment: .leading)
                Picker("", selection: Binding(
                    get: { controller.displayFormat },
                    set: { newFormat in
                        controller.displayFormat = newFormat
                        preferences.displayFormat = newFormat
                        controller.updateStatusItemTitle()
                    }
                )) {
                    ForEach(DisplayFormat.allCases, id: \.self) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Text("Refresh:")
                    .foregroundColor(.secondary)
                    .frame(width: labelWidth, alignment: .leading)
                Picker("", selection: Binding(
                    get: { controller.refreshInterval },
                    set: { newInterval in
                        controller.refreshInterval = newInterval
                        preferences.refreshInterval = newInterval.rawValue
                        controller.systemMonitor.updateRefreshInterval(newInterval.rawValue)
                    }
                )) {
                    ForEach(RefreshInterval.allCases, id: \.self) { interval in
                        Text(interval.displayName).tag(interval)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Text("Temp Unit:")
                    .foregroundColor(.secondary)
                    .frame(width: labelWidth, alignment: .leading)
                Picker("", selection: Binding(
                    get: { controller.temperatureUnit },
                    set: { newUnit in
                        controller.temperatureUnit = newUnit
                        preferences.temperatureUnit = newUnit
                        controller.updateStatusItemTitle()
                    }
                )) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { unit in
                        Text(unit.rawValue).tag(unit)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Metrics

    private var metricsSection: some View {
        SettingsSection("Menu Bar Metrics") {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    metricToggle("CPU", get: { preferences.showCPU }, set: { preferences.showCPU = $0 })
                    metricToggle("Memory", get: { preferences.showMemory }, set: { preferences.showMemory = $0 })
                    metricToggle("Disk", get: { preferences.showDisk }, set: { preferences.showDisk = $0 })
                    metricToggle("Temperature", get: { preferences.showTemperature }, set: { preferences.showTemperature = $0 })
                }
                VStack(alignment: .leading, spacing: 6) {
                    metricToggle("Battery", get: { preferences.showBattery }, set: { preferences.showBattery = $0 })
                    metricToggle("Thermal Pressure", get: { preferences.showThermalPressure }, set: { preferences.showThermalPressure = $0 })
                    metricToggle("Memory Pressure", get: { preferences.showMemoryPressure }, set: { preferences.showMemoryPressure = $0 })
                    metricToggle("Uptime", get: { preferences.showUptime }, set: { preferences.showUptime = $0 })
                }
            }

            Text("At least one metric stays visible. Each one adds width to the menu bar item.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    /// Turning a metric off recreates the status item, and the last one cannot be turned off at
    /// all: an empty status item leaves nothing to click on to get back here.
    private func metricToggle(_ title: String, get: @escaping () -> Bool, set: @escaping (Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(
            get: get,
            set: { newValue in
                if !newValue && !controller.canDisableVisibleMetric() {
                    controller.showLastMetricWarning()
                    return
                }
                set(newValue)
                controller.updateStatusItemTitle()
            }
        ))
        .toggleStyle(.checkbox)
    }

    // MARK: - General

    private var generalSection: some View {
        SettingsSection("General") {
            Toggle("Launch at login", isOn: Binding(
                get: { preferences.launchAtLogin },
                set: { preferences.launchAtLogin = $0 }
            ))
            .toggleStyle(.checkbox)

            if BuildInfo.isDevBuild {
                Text("A dev build never registers a login item: it would point macOS at a build product.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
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

private struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Small "Dev" / "Release" tag so the running build is never in doubt. A dev build and the
/// installed release run side by side under different bundle ids and draw identical numbers.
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
