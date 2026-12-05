import Cocoa
import SwiftUI
import Combine

/// Owns the status item, the popover and the Settings window for the app's lifetime, and is the one
/// place that turns preference and sample changes into UI updates and sampling needs.
final class MenuBarController: NSObject {
    private let preferences: UserPreferencesManager
    private let systemMonitor: SystemMonitor
    private var stats: SystemStats

    private let statusItem: NSStatusItem
    private let statusView: StatusItemView
    private let popover = NSPopover()
    private lazy var popoverHost = NSHostingController(rootView: popoverView)
    private var settingsWindow: NSWindow?
    private var globalClickMonitor: Any?
    private var lastSamplingNeeds: SamplingNeeds?
    private var cancellables = Set<AnyCancellable>()

    init(preferences: UserPreferencesManager = .shared) {
        let monitor = SystemMonitor()
        self.preferences = preferences
        systemMonitor = monitor
        stats = monitor.currentStats

        let width = StatusItemView.width(for: preferences.displayFormat, kinds: preferences.orderedVisibleMetrics)
        statusItem = NSStatusBar.system.statusItem(withLength: width)
        statusView = StatusItemView(frame: NSRect(x: 0, y: 0, width: width, height: NSStatusBar.system.thickness))
        super.init()

        statusView.onClick = { [weak self] secondary in
            if secondary {
                self?.showContextMenu()
            } else {
                self?.togglePopover()
            }
        }
        statusItem.view = statusView
        setUpPopover()

        refreshStatusItem()
        updateSamplingNeeds(popoverOpen: false)
        observe()
    }

    deinit {
        removeClickMonitor()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func observe() {
        // The monitor publishes on the main queue. `@Published` emits before the property changes, so
        // the sink keeps the value it is handed rather than reading it back.
        systemMonitor.$currentStats
            .dropFirst()
            .sink { [weak self] stats in
                self?.stats = stats
                self?.refreshStatusItem()
                self?.refreshPopover()
            }
            .store(in: &cancellables)

        // The single call site for the interval, including the stored one at launch.
        preferences.$refreshInterval
            .removeDuplicates()
            .sink { [weak self] interval in self?.systemMonitor.updateRefreshInterval(interval.rawValue) }
            .store(in: &cancellables)

        Publishers.MergeMany(
            preferences.$displayFormat.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            preferences.$temperatureUnit.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            preferences.$visibleMetrics.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            preferences.$highlightsHighValues.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            preferences.$showsMicroBars.dropFirst().map { _ in () }.eraseToAnyPublisher()
        )
        // Deferred so the preferences are read after the change has landed.
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            guard let self else { return }
            refreshStatusItem()
            refreshPopover()
            updateSamplingNeeds(popoverOpen: popover.isShown)
        }
        .store(in: &cancellables)
    }

    // MARK: - Status Item

    private func refreshStatusItem() {
        let unit = preferences.temperatureUnit
        let metrics = preferences.orderedVisibleMetrics.map { StatusItemView.Metric(kind: $0, stats: stats, unit: unit) }
        let changed = statusView.update(
            metrics: metrics,
            format: preferences.displayFormat,
            highlightsHighValues: preferences.highlightsHighValues,
            showsMicroBars: preferences.showsMicroBars
        )
        guard changed else { return }

        let width = statusView.preferredWidth
        guard statusItem.length != width else { return }
        statusItem.length = width
        statusView.frame.size.width = width
    }

    private func updateSamplingNeeds(popoverOpen: Bool) {
        let needs = SamplingNeeds(
            temperature: popoverOpen || preferences.isVisible(.temperature),
            battery: popoverOpen || preferences.isVisible(.battery)
        )
        guard needs != lastSamplingNeeds else { return }
        lastSamplingNeeds = needs
        systemMonitor.updateSamplingNeeds(needs)
    }

    private func showContextMenu() {
        let menu = NSMenu()
        // Without a target AppKit searches the responder chain, which this controller is not in, and disables both items.
        menu.addItem(withTitle: "Settings…", action: #selector(showSettingsWindow), keyEquivalent: ",").target = self
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Quit MacStats", action: #selector(quitApp), keyEquivalent: "q").target = self
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: statusView.bounds.height), in: statusView)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Popover

    private func setUpPopover() {
        popoverHost.sizingOptions = .preferredContentSize
        popover.behavior = .transient
        popover.contentViewController = popoverHost
        popover.delegate = self
    }

    private var popoverView: MenuBarPopoverView {
        MenuBarPopoverView(
            content: PopoverContent(stats: stats, temperatureUnit: preferences.temperatureUnit),
            actions: popoverActions
        )
    }

    private lazy var popoverActions = PopoverActions(
        openSettings: { [weak self] in self?.showSettingsWindow() },
        openActivityMonitor: { ActivityMonitor.open($0) },
        openProjectPage: {
            guard let url = URL(string: "https://github.com/rakodev/mac-stats") else { return }
            NSWorkspace.shared.open(url)
        }
    )

    /// Only while it is open: a closed popover is brought up to date as it opens.
    private func refreshPopover() {
        guard popover.isShown else { return }
        popoverHost.rootView = popoverView
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        popoverHost.rootView = popoverView
        popover.show(relativeTo: statusView.bounds, of: statusView, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        // The app is never active, so a transient popover does not see clicks in other apps by itself.
        removeClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.popover.performClose(nil)
        }
        updateSamplingNeeds(popoverOpen: true)
    }

    private func removeClickMonitor() {
        guard let monitor = globalClickMonitor else { return }
        NSEvent.removeMonitor(monitor)
        globalClickMonitor = nil
    }

    // MARK: - Settings

    /// Opens Settings, or brings it forward when it is already open.
    @objc func showSettingsWindow() {
        if popover.isShown {
            popover.performClose(nil)
        }

        // The app runs `.accessory`, so without activating the window opens behind the frontmost app.
        NSApp.activate(ignoringOtherApps: true)
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let settingsView = SettingsView(
            preferences: preferences,
            onDismiss: { [weak self] in self?.settingsWindow?.close() }
        )

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsView.windowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacStats Settings"
        window.contentView = NSHostingView(rootView: settingsView)
        window.contentMinSize = SettingsView.minimumSize
        // Released by `windowWillClose` dropping our reference, not by AppKit while it is still closing it.
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }
}

extension MenuBarController: NSPopoverDelegate {
    /// Every way the popover closes ends here: a status item click, Esc, an outside click, the gear.
    func popoverDidClose(_ notification: Notification) {
        removeClickMonitor()
        updateSamplingNeeds(popoverOpen: false)
    }
}

extension MenuBarController: NSWindowDelegate {
    /// Also on returning from System Settings, where the user can switch the login item off.
    func windowDidBecomeKey(_ notification: Notification) {
        preferences.refreshLaunchAtLogin()
    }

    /// However the window was closed, so the next Settings click builds a new one instead of reviving a dead one.
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === settingsWindow else { return }
        settingsWindow = nil
    }
}
