import SwiftUI
import ServiceManagement

@main
struct MacStatsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        // Menu bar only app - need at least one scene but we'll hide it
        WindowGroup {
            EmptyView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 1, height: 1)
    }
}

// MARK: - App Delegate
class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarController: MenuBarController!
    private var terminationSignalSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide dock icon since this is a menu bar only app
        NSApp.setActivationPolicy(.accessory)

        installTerminationSignalHandler()
        terminateOtherInstances()

        // Hide any existing windows
        NSApp.windows.forEach { window in
            window.close()
        }

        // Initialize menu bar controller
        menuBarController = MenuBarController()

        // A new version means the bundle on disk was replaced, which leaves the login item
        // pointing at a bundle that no longer exists. Re-registering repairs it. Only the
        // registration is repeated: forcing the preference back to true here used to switch
        // launch at login on again for anyone who had deliberately turned it off, on every
        // single upgrade. A fresh install still defaults to on through UserPreferencesManager.
        let currentVersion = BuildInfo.shortVersion
        let lastVersion = UserDefaults.standard.string(forKey: "lastAppVersion") ?? ""
        if currentVersion != lastVersion {
            UserDefaults.standard.set(currentVersion, forKey: "lastAppVersion")
        }

        // Register login item if enabled.
        //
        // Never from a dev build: `SMAppService.mainApp` registers the bundle that is running, so
        // a dev build would hand macOS a path inside DerivedData to launch at every login, and
        // that path stops existing the next time the build directory is cleaned.
        if UserPreferencesManager.shared.launchAtLogin && !BuildInfo.isDevBuild {
            DispatchQueue.global(qos: .utility).async {
                try? SMAppService.mainApp.register()
            }
        }

        // Prevent app from terminating when last window closes
        NSApp.delegate = self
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