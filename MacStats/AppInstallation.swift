import AppKit
import Security
import os

/// Notices when an installer has replaced the running bundle on disk, and moves the user onto the new copy.
///
/// `brew upgrade --cask` moves the old bundle aside and the new one into the same path without quitting
/// the app: Homebrew cannot see a menu bar app started as a login item, and `open` only activates the
/// old process. Without this the old code keeps running until the next restart.
enum AppInstallation {
    private static let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "Install")

    static var bundleURL: URL {
        Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL
    }

    /// The inode changes when a different file is moved into our path; `cdHash` is the code identity
    /// macOS itself uses, and changes on every build.
    struct BinaryFingerprint: Equatable {
        let inode: UInt64
        let cdHash: Data?

        var isUsable: Bool { inode != 0 }
    }

    /// Must be read at launch: a first read taken after an upgrade would describe the new bundle.
    static let launchFingerprint: BinaryFingerprint = fingerprint(ofExecutableAt: bundleURL)

    static func fingerprint(ofExecutableAt bundle: URL) -> BinaryFingerprint {
        BinaryFingerprint(inode: inodeOfExecutable(in: bundle), cdHash: codeDirectoryHash(for: bundle))
    }

    private static func inodeOfExecutable(in bundle: URL) -> UInt64 {
        let name = Bundle.main.executableURL?.lastPathComponent ?? "MacStats"
        var status = stat()
        return stat(bundle.appendingPathComponent("Contents/MacOS/\(name)").path, &status) == 0 ? status.st_ino : 0
    }

    private static func codeDirectoryHash(for bundle: URL) -> Data? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return nil }

        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let dictionary = information as? [String: Any] else { return nil }

        return dictionary[kSecCodeInfoUnique as String] as? Data
    }

    static func wasReplacedInPlace() -> Bool {
        let launch = launchFingerprint
        guard launch.isUsable else { return false }

        // The inode first: reading a signature hashes part of the binary, and can only say something
        // once a different file is at our path.
        let inode = inodeOfExecutable(in: bundleURL)
        guard inode != 0, inode != launch.inode else { return false }

        return wasReplaced(launch: launch, current: fingerprint(ofExecutableAt: bundleURL))
    }

    /// Only a different file with a different code identity counts, so an identical build copied into
    /// place again never restarts the app.
    static func wasReplaced(launch: BinaryFingerprint, current: BinaryFingerprint) -> Bool {
        guard launch.isUsable, current.isUsable, current.inode != launch.inode else { return false }

        // Mid-upgrade the new bundle can be only partly written, so an unreadable signature is "not yet".
        guard let currentHash = current.cdHash, let launchHash = launch.cdHash else { return false }
        return currentHash != launchHash
    }

    /// Starts the new copy and quits this one only once that copy has finished launching, so a bundle
    /// that cannot start leaves the user on the old version rather than on nothing. `onFailure` runs
    /// on the main queue when this copy stays.
    static func relaunchAfterInPlaceUpdate(onFailure: @escaping () -> Void) {
        let destination = bundleURL
        if let replacement = newerInstance(runningFrom: destination) {
            logger.info("Bundle was replaced on disk and the new copy is already running")
            quit(onceRunning: replacement, onFailure: onFailure)
            return
        }

        logger.info("Bundle was replaced on disk; starting the new copy")
        let configuration = NSWorkspace.OpenConfiguration()
        // Without this, macOS activates this process, which is the one that has to go.
        configuration.createsNewApplicationInstance = true
        configuration.activates = false

        NSWorkspace.shared.openApplication(at: destination, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                guard let app, error == nil else {
                    logger.error("Could not start the new copy: \(error?.localizedDescription ?? "no application", privacy: .public)")
                    onFailure()
                    return
                }
                quit(onceRunning: app, onFailure: onFailure)
            }
        }
    }

    /// The new copy's own takeover (`AppDelegate.terminateOtherInstances`) usually quits us first.
    private static func quit(onceRunning app: NSRunningApplication, attemptsLeft: Int = 40, onFailure: @escaping () -> Void) {
        if app.isTerminated {
            logger.error("The new copy exited during launch; staying on this one")
            onFailure()
        } else if app.isFinishedLaunching {
            NSApp.terminate(nil)
        } else if attemptsLeft > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                quit(onceRunning: app, attemptsLeft: attemptsLeft - 1, onFailure: onFailure)
            }
        } else {
            logger.error("The new copy did not finish launching; ending it and staying on this one")
            app.forceTerminate()
            onFailure()
        }
    }

    /// A copy started from our path after us can only be the new build: an older binary started then
    /// would have quit us through its own takeover.
    private static func newerInstance(runningFrom bundle: URL) -> NSRunningApplication? {
        let ownProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        let ownLaunchDate = NSRunningApplication.current.launchDate ?? .distantPast

        return NSWorkspace.shared.runningApplications.first { app in
            app.bundleIdentifier == BuildInfo.bundleIdentifier
                && app.processIdentifier != ownProcessIdentifier
                && !app.isTerminated
                && (app.launchDate ?? .distantPast) > ownLaunchDate
                && app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == bundle
        }
    }
}

/// Watches the folder holding the bundle, since an installer replaces an app by moving a new bundle
/// into it. A kqueue source costs nothing while the folder is quiet; the checks run only after a change.
final class InPlaceUpdateWatcher {
    private let queue = DispatchQueue(label: "com.macstats.in-place-update", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var checksLeft = 0
    private var isHandingOff = false
    // Per change to the folder, so a bundle that cannot launch is never retried in a loop.
    private var handoffsLeft = 3
    // Main thread only: a check already running keeps the watcher alive after its owner lets go.
    private var isStopped = false

    /// Nil for a dev build: `run.sh` replaces it on every build and restarts it itself.
    init?() {
        guard !BuildInfo.isDevBuild else { return nil }
        queue.async { self.start() }
    }

    deinit {
        source?.cancel()
    }

    /// Call on the main thread when Sparkle starts installing, whose own relaunch must be the only one.
    func stop() {
        isStopped = true
    }

    private func start() {
        _ = AppInstallation.launchFingerprint

        let descriptor = open(AppInstallation.bundleURL.deletingLastPathComponent().path, O_EVTONLY)
        guard descriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: queue)
        source.setEventHandler { [weak self] in
            self?.handoffsLeft = 3
            self?.folderChanged()
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    // A copy can still be landing when the folder changes, so look again for about 20 seconds.
    private func folderChanged() {
        let wasIdle = checksLeft == 0
        checksLeft = 10
        if wasIdle { scheduleCheck() }
    }

    private func scheduleCheck() {
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.check() }
    }

    private func check() {
        guard !isHandingOff else { return }
        guard handoffsLeft > 0, AppInstallation.wasReplacedInPlace() else {
            checksLeft -= 1
            if checksLeft > 0 { scheduleCheck() }
            return
        }

        handoffsLeft -= 1
        isHandingOff = true
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isStopped else { return }
            AppInstallation.relaunchAfterInPlaceUpdate { [weak self] in
                self?.queue.async { self?.handoffFailed() }
            }
        }
    }

    private func handoffFailed() {
        isHandingOff = false
        checksLeft = 0
        folderChanged()
    }
}
