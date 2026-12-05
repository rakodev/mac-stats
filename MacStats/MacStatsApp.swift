import SwiftUI

@main
struct MacStatsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    // An `App` needs a scene, and a Settings scene is the one that opens no window at launch. The real
    // Settings window is `MenuBarController`'s, so the scene's Cmd-, command is removed with it.
    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {}
        }
    }
}

// MARK: - App Delegate
class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) static weak var current: AppDelegate?
    private(set) var menuBarController: MenuBarController?
    private var terminationSignalSource: DispatchSourceSignal?
    private var inPlaceUpdateWatcher: InPlaceUpdateWatcher?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.current = self
        NSApp.setActivationPolicy(.accessory)

        // The test host is the Debug app under the dev copy's bundle id: a normal launch would quit that
        // copy, add a second status item and write its preferences.
        guard !BuildInfo.isHostingTests else { return }

        installTerminationSignalHandler()
        inPlaceUpdateWatcher = InPlaceUpdateWatcher()
        // Sparkle quits and relaunches the app itself; the watcher must not start a second copy alongside.
        SoftwareUpdater.shared.start { [weak self] in
            self?.inPlaceUpdateWatcher?.stop()
            self?.inPlaceUpdateWatcher = nil
        }

        menuBarController = MenuBarController()
        // Only once this copy has its own status item, so a copy that fails to start never leaves
        // the user with none.
        terminateOtherInstances()

        // An upgrade replaces the bundle the login item points at, and registering again repairs it.
        // Only the registration repeats, never the choice: a user who switched it off stays off.
        if UserPreferencesManager.shared.wantsLaunchAtLogin {
            LoginItem.setEnabled(true)
        }
    }

    /// Turn SIGTERM into an orderly AppKit shutdown.
    ///
    /// The Homebrew cask stops the app with `uninstall signal: ["TERM", ...]` before it replaces
    /// the bundle. The default disposition for SIGTERM kills the process outright, so
    /// `applicationWillTerminate` never runs and the status item and sampling timer are torn down
    /// by process death rather than cleanly.
    private func installTerminationSignalHandler() {
        signal(SIGTERM, SIG_IGN)

        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            NSApp.terminate(nil)
        }
        source.resume()
        terminationSignalSource = source
    }

    /// Ask any older copy of *this same* app to quit.
    ///
    /// Two instances mean two status items drawing the same numbers, two sampling timers, and two
    /// writers for one preferences domain. It happens when the bundle is replaced under a running
    /// process, which is exactly what a Homebrew upgrade does. The newest binary wins, so an
    /// upgrade can never leave the user with nothing running.
    ///
    /// A dev build has its own bundle id, so a release copy is never affected by this.
    private func terminateOtherInstances() {
        let duplicates = olderRunningInstances()
        guard !duplicates.isEmpty else { return }

        for duplicate in duplicates {
            duplicate.terminate()
        }

        // `terminate()` posts a quit Apple event, which macOS can drop silently. Escalate rather
        // than assume it worked: SIGTERM is handled cleanly above, and only a process that ignores
        // that too gets forced.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let survivors = self?.olderRunningInstances(), !survivors.isEmpty else { return }
            for survivor in survivors {
                kill(survivor.processIdentifier, SIGTERM)
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let stubborn = self?.olderRunningInstances(), !stubborn.isEmpty else { return }
                for instance in stubborn {
                    instance.forceTerminate()
                }
            }
        }
    }

    /// Running copies that share our bundle id and started before we did. Only older instances are
    /// ever asked to quit: a symmetric rule would have two simultaneous starts kill each other.
    private func olderRunningInstances() -> [NSRunningApplication] {
        let ownProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        let ownLaunchDate = NSRunningApplication.current.launchDate ?? Date()

        return NSWorkspace.shared.runningApplications.filter { app in
            guard app.bundleIdentifier == BuildInfo.bundleIdentifier,
                  app.processIdentifier != ownProcessIdentifier,
                  !app.isTerminated else { return false }
            guard let launchDate = app.launchDate else { return true }
            return launchDate < ownLaunchDate
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        return false
    }
}