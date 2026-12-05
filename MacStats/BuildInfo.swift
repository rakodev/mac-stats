import Foundation

/// Single source of truth for identifying which build of MacStats is running.
///
/// Debug builds carry the bundle id `com.macstats.app.dev` so macOS treats them as a separate app.
/// That matters for two things the release build owns and a dev build must not touch:
/// the Automation grant that lets the popover drive Activity Monitor, and the login item
/// registered through `SMAppService`, which points at whichever bundle registered it. Sharing one
/// identifier meant a dev run could take the installed app's login item and leave macOS launching
/// a build product out of DerivedData.
enum BuildInfo {
    static let bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "com.macstats.app"

    static let isDebugBuild: Bool = {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }()

    /// True for anything that is not a shipped release: a Debug build, however it was launched.
    static let isDevBuild: Bool = bundleIdentifier.hasSuffix(".dev") || isDebugBuild

    /// True when `xcodebuild test` launched this process to host the unit tests rather than to be used.
    static let isHostingTests: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
            || environment["XCTestSessionIdentifier"] != nil
    }()

    /// Short label shown in the UI so two copies running side by side are tellable apart.
    static var channelName: String {
        isDevBuild ? "Dev" : "Release"
    }

    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    }

    /// e.g. "0.1.5 (6)". Read from the bundle, so `build.sh`'s version bump carries it with no edit.
    static var versionString: String {
        "\(shortVersion) (\(buildNumber))"
    }

    /// Identifying detail for tooltips and support reports. Never shown inline in the UI.
    static var diagnosticSummary: String {
        "\(bundleIdentifier)\n\(Bundle.main.bundlePath)"
    }
}
