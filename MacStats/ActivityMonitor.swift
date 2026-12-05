import AppKit
import os

enum ActivityMonitor {
    private static let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "ActivityMonitor")

    enum Tab {
        case cpu
        case memory
        case disk
    }

    /// Activity Monitor has no scripting dictionary, so `tab` cannot be selected: it opens on the tab it last showed.
    static func open(_ tab: Tab) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else {
            logger.error("Activity Monitor is not installed")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            guard let error else { return }
            logger.error("Could not open Activity Monitor: \(error.localizedDescription, privacy: .public)")
        }
    }
}
