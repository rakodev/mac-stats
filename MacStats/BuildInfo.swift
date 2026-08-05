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

    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }
}
