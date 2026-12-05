import Foundation
import Sparkle
import os

/// Keeps a release build current through Sparkle with no UI at all: a daily check, a background download,
/// then install and relaunch at once. Updates are mandatory by the owner's decision, so there is no
/// setting, and every launch forces the automatic options back on in case `defaults write` turned them off.
@MainActor
final class SoftwareUpdater: NSObject {
    static let shared = SoftwareUpdater()

    nonisolated private static let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "Update")

    private var updater: SPUUpdater?
    private var onWillInstall: (() -> Void)?

    var isRunning: Bool { updater != nil }

    /// `onWillInstall` runs on the main thread once Sparkle is about to quit the app to install an update.
    func start(onWillInstall: @escaping () -> Void) {
        guard !BuildInfo.isDevBuild, !BuildInfo.isHostingTests, updater == nil else { return }
        self.onWillInstall = onWillInstall

        let updater = SPUUpdater(
            hostBundle: .main,
            applicationBundle: .main,
            userDriver: SPUStandardUserDriver(hostBundle: .main, delegate: self),
            delegate: self
        )
        updater.automaticallyChecksForUpdates = true
        updater.automaticallyDownloadsUpdates = true

        do {
            try updater.start()
            self.updater = updater
        } catch {
            Self.logger.error("Updater did not start: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension SoftwareUpdater: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        immediateInstallHandler()
        return true
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        Self.logger.notice("Installing \(item.displayVersionString, privacy: .public) and relaunching")
        onWillInstall?()
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let error = error as NSError
        guard !(error.domain == SUSparkleErrorDomain && error.code == Int(SUError.noUpdateError.rawValue)) else { return }
        Self.logger.error("Update check failed: \(error.localizedDescription, privacy: .public)")
    }
}

// An update Sparkle cannot install unattended (no write access to the app's folder, say) reaches the user
// driver as a scheduled update; declining to show it leaves it unshown until the next launch tries again.
extension SoftwareUpdater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        Self.logger.notice("Skipped \(update.displayVersionString, privacy: .public): it cannot be installed without asking the user")
    }
}
