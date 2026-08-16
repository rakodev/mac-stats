# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

MacStats is a lightweight macOS menu bar app that shows real-time CPU, Memory, aggregate Disk usage (main volume `/`), and optional system health metrics. It is a menu bar only app (no dock icon by default, `.accessory` activation policy) built with SwiftUI + AppKit. The design priority is minimal overhead: small binary, low CPU, few allocations, and values that stay aligned with Activity Monitor where Activity Monitor exposes comparable metrics.

Bundle id: `com.macstats.app`. Requires macOS 13.0+ and Xcode 15+ to build. Universal binary (Apple Silicon + Intel). No third-party dependencies.

## Commands

```bash
make dev      # Debug build via xcodebuild (dev-build.sh)
make run      # clean + dev build, then launch the app from DerivedData (run.sh)
make build    # Release build, sign, notarize, staple, produce ZIP/DMG (build.sh)
make release  # Full release: version bump, git tag, GitHub release, Homebrew tap (build.sh release)
make clean    # Remove build/, DerivedData, kill the dev MacStats process
```

There is no automated test target. Verification is manual: build, launch, and compare values against Activity Monitor (see Verification below).

To iterate quickly on code, `make run` rebuilds and relaunches. `run.sh` finds the built `.app` under `~/Library/Developer/Xcode/DerivedData` and `open`s it, first killing any process running from that same path. Neither script may go back to a bare `pkill -f MacStats`: that also killed the user's installed copy in `/Applications`, which is not ours to stop.

### Finish every change with `./run.sh`

`make dev` writes a new bundle into DerivedData and leaves the running process alone, so the app in the menu bar keeps executing the binary that was last launched. A change can therefore be finished and building cleanly while the menu bar still shows the old behaviour, which reads as the work not having been done. There is no test target here either, so a build on its own is the weakest evidence in this repo.

`./run.sh` (or `make run`) is what closes that gap: it kills the process running from the built path and `open`s the freshly built one. Run it after implementing anything, before reporting the work as done, and say that the running dev build now carries the change. Only the Debug build is touched, since it is killed by its exact DerivedData path and carries its own bundle id, so an installed release copy in `/Applications` keeps running.

## Dev and release builds side by side

The Debug configuration builds as `com.macstats.app.dev` (display name "Mac Stats Dev"); only Release uses `com.macstats.app`. `BuildInfo.isDevBuild` is the single check, and two things depend on it:

- **Automation grant.** The popover drives Activity Monitor with an Apple event, and macOS keys that consent on the bundle id plus the code signing requirement recorded when it was granted. A dev build sharing the release id would either steal the grant or be refused while System Settings still shows MacStats as allowed.
- **Login item.** `SMAppService.mainApp` registers whichever bundle is running, so a dev build would ask macOS to launch a DerivedData build product at every login, and that path stops existing the next time the build folder is cleaned. Dev builds therefore never register a login item at all.

Only one copy of the release app should exist, in `/Applications`. Extra copies under one bundle id break the Automation grant, show up as duplicate entries in Spotlight, and let a stale copy claim the login item. `build.sh` deletes and unregisters `build/export/MacStats.app` after packaging it (`--keep-export` opts out). To check the machine:

```bash
mdfind "kMDItemCFBundleIdentifier == 'com.macstats.app'"
```

## Signing rules

`build.sh` re-signs the exported app to pin the designated requirement, and that re-sign MUST pass `--entitlements`: `codesign --force` replaces the signature wholesale, so omitting it ships an app with no entitlements at all. Every release up to 0.1.4 did exactly that. The build now fails if the shipped signature is missing the declared entitlements or carries debug-only `get-task-allow`. Never change the pinned requirement or the release bundle id: together they are what keeps a user's Automation consent valid across upgrades.

## Architecture

All source is in `MacStats/`. The flow is: `SystemMonitor` samples raw metrics on a timer, publishes a `SystemStats` struct, and `MenuBarController` observes it and drives a custom `NSView` in the status item plus a SwiftUI popover.

- **`MacStatsApp.swift`** - `@main` entry. Uses an empty hidden `WindowGroup` and an `AppDelegate` that sets `.accessory` activation policy, closes stray windows, and instantiates the single `MenuBarController`. On version change or first launch it re-enables launch at login via `SMAppService`.
- **`SystemMonitor.swift`** - Sampling. `ObservableObject` publishing `currentStats: SystemStats`. A `Timer` fires at the refresh interval; sampling runs on a background queue and results are pushed back on the main queue.
  - CPU: `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`, aggregated across cores, computed as a delta of ticks (user + system + nice) over total ticks vs the previous sample. First sample reads 0 (no previous snapshot).
  - Memory: `host_statistics64(HOST_VM_INFO64)`. "App Memory" style = (active + wired + compressed) pages x page size, over `physicalMemory`. Inactive, free, and speculative are deliberately excluded to match Activity Monitor's App Memory.
  - Disk: `FileManager.attributesOfFileSystem(forPath: "/")`, used = total - free. Root volume only.
  - Temperature: `TemperatureReader` uses Apple Silicon IOHID PMU die sensors first, returning the hottest `PMU tdie*` reading as CPU Die. Falls back to `SMCTemperatureReader` on Intel, preferring CPU proximity (`TC0P`). Returns `nil` when no compatible sensor is available.
  - Battery: `IOPSCopyPowerSourcesInfo/List` + `IOPSGetPowerSourceDescription`, internal battery only. Returns `nil` on desktops/no internal battery.
  - Thermal Pressure: `ProcessInfo.processInfo.thermalState`.
  - Memory Pressure: `DispatchSource.makeMemoryPressureSource`, tracked as Normal/Warning/Critical.
  - Uptime: `ProcessInfo.processInfo.systemUptime`.
- **`MenuBarController.swift`** - Owns the `NSStatusItem`, the `StatusItemView`, the SwiftUI popover (`MenuBarPopoverView`), and the settings window. Observes `SystemMonitor.$currentStats` and `UserPreferencesManager` publishers via Combine. Left click toggles the popover; right click shows a context menu (Settings + Quit). Also holds the static AppleScript helpers for Activity Monitor.
- **`SettingsView.swift`** - Every preference, plus the version footer. Hosted in `settingsWindow`, an `NSWindow` built by `MenuBarController.showSettingsWindow()` and opened from the popover's gear button or the right-click menu. The window is reused while open and the reference is dropped in `windowWillClose`, which is also what releases it (`isReleasedWhenClosed` is false, and the hosting view holds the controller, so a live window is a retain cycle until then). The app is `.accessory`, so `NSApp.activate(ignoringOtherApps:)` is required or the window opens behind whatever the user was looking at.
- **`StatusItemView.swift`** - Custom `NSView` that draws the menu bar content directly (icons + values) rather than using a status item title string. Two `LayoutStyle`s: `.horizontal` (SF Symbol icon beside value) and `.vertical` (short label CPU/MEM/SSD/TMP above value). Positions are fixed pixel offsets to prevent jitter. Icons are template images cached per metric kind and regenerated on appearance (light/dark) change.
- **`UserPreferences.swift`** - `UserPreferencesManager.shared`, an `ObservableObject` whose `@Published` properties persist to `UserDefaults` in `didSet`. Also contains `TemperatureUnit`, `ThemeManager` (light/dark/system via `NSApp.appearance`), and the `Theme` enum.
- **`ContentView.swift`** - Minimal placeholder view (the app is menu bar only, so this is rarely shown).

### Key types

- `DisplayFormat` (in `MenuBarController.swift`): `.compact` and `.vertical` only. Default is `.vertical`. (Note: `.github/copilot-instructions.md` and `CHANGELOG.md` mention older `.detailed`/`.cpuOnly`/`.memoryOnly` cases that no longer exist.)
- `RefreshInterval` (Double seconds): `.oneSecond`, `.twoSeconds` (default), `.fiveSeconds`, `.tenSeconds`.
- `TemperatureUnit`: `.celsius` (default) and `.fahrenheit`. Sampling remains Celsius; conversion happens at display formatting.
- Metric visibility is independent of format via per-metric `show...` prefs. CPU/Memory/Disk default on; Temperature, Battery, Thermal Pressure, Memory Pressure, and Uptime default off. At least one metric must stay enabled (`showLastMetricWarning` blocks disabling the last one).

### Preferences wiring

Preferences are stored in two places that are kept in sync: `UserPreferencesManager` is the persisted source of truth, and `MenuBarController` mirrors `displayFormat`/`refreshInterval` into its own `@Published` props for SwiftUI bindings. When changing a preference from the settings window, update both the controller and the manager, then call the relevant update method (see how the `SettingsView` pickers do it). Changing metric visibility recreates the status item; changing format resizes it. Width is based on visible metric count (vertical = 30pt per metric, horizontal = 48pt per metric plus 6pt padding).

## Activity Monitor integration

Clicking CPU / Memory / Disk in the popover runs an `NSAppleScript` that activates Activity Monitor and selects the matching tab (`openActivityMonitorCPU/Memory/Disk`, static on `MenuBarController`). This needs the Automation permission and works whether or not Activity Monitor is already open. The app is not sandboxed (`MacStats.entitlements` sets `app-sandbox` false), which AppleScript control and filesystem stats depend on.

## Product scope (goals and non-goals)

Keep the feature set minimal. In scope: CPU %, Memory %, single-volume Disk %, optional CPU temperature, optional Battery %, optional Thermal Pressure, optional Memory Pressure, optional Uptime in the menu bar, plus an optional detail popover and lightweight settings.

Out of scope (do not add without a strong, validated reason): per-process breakdowns, GPU or network metrics, disk IO or per-volume panels, historical charts or logging, extra windows. When asked for broader metrics, confirm alignment with this minimal scope first.

## Performance and correctness constraints

- Do not sample more often than 1s.
- Keep sampling and formatting off the main thread; only update UI on the main thread.
- Never reset the previous CPU snapshot unexpectedly; the delta depends on it (skipping the diff shows ~0% or spikes).
- Do not enumerate processes. One filesystem attribute fetch per interval, root volume only.
- Temperature is best-effort via IOHID on Apple Silicon and private AppleSMC keys on Intel. Keep it optional, tolerate `nil`, and do not require privileged tools like `powermetrics`.
- Keep memory logic as App Memory (active + wired + compressed); mixing in free/inactive/speculative breaks alignment with Activity Monitor. Re-validate after macOS updates.
- Prefer small pure helpers in `SystemMonitor` for new metrics. Keep enums exhaustive with switch statements. No third-party deps for trivial formatting. Watch menu bar width impact before adding text.

## Verification (manual)

Typical checks after a change: `make dev` / `make build` succeed; the status item shows enabled metrics and updates; settings persist across relaunch; Activity Monitor tab switching works both when it is open and closed; values track Activity Monitor under load where comparable (stress test at 1s refresh with a CPU-heavy task). For temperature, verify the popover either shows a CPU sensor value or a stable Unavailable state.

## Release and distribution

`build.sh` signs with a Developer ID cert and notarizes using the `MacClipboard-Notarize` keychain profile (shared with a sibling app). `make release` also bumps `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` in `project.pbxproj`, tags, pushes, creates a GitHub release, and updates the Homebrew cask in `rakodev/homebrew-tap`. See `DISTRIBUTION.md` for signing/notarization setup and troubleshooting.

## Task tracking

Track product and engineering work in `docs/`:

- `docs/BACKLOG.md` - committed, actionable tasks (priority P0/P1/P2, evidence, acceptance criteria, verification).
- `docs/FOLLOWUPS.md` - lower-confidence ideas not yet ready for the backlog.
- `docs/BACKLOG_ARCHIVE.md` - completed tasks with date, summary, and verification used.

Workflow: add actionable issues found during work to `BACKLOG.md`, softer ideas to `FOLLOWUPS.md`, and move items to `BACKLOG_ARCHIVE.md` when done. Keep items concrete (affected area, why it matters, what done means, how to verify).
