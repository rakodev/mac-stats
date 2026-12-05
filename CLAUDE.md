# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

MacStats is a lightweight macOS menu bar app that shows real-time CPU, Memory, aggregate Disk usage (main volume `/`), and optional system health metrics. It is a menu bar only app (`.accessory` activation policy, no Dock icon) built with SwiftUI + AppKit. The design priority is minimal overhead: small binary, low CPU, few allocations, and values that match what macOS itself reports (Activity Monitor, Finder, `uptime`).

Bundle id: `com.macstats.app`. Requires macOS 13.0+ to run and Xcode 16+ to build. Universal binary (Apple Silicon + Intel). One third-party dependency, Sparkle 2 (SwiftPM, pinned in the committed `Package.resolved`), for updates; add no other without the owner's decision.

## Commands

```bash
make dev      # Debug build via xcodebuild (dev-build.sh); does not launch
make run      # Debug build once, then relaunch the dev app from DerivedData (run.sh); leaves build/ alone
make test     # xcodebuild test -project MacStats.xcodeproj -scheme MacStats -destination 'platform=macOS'
make build    # build.sh: Release build, sign, notarize, staple, validate, ZIP + DMG in build/; no prompts
make release  # build.sh release: preflight, build, validate, then commit bump, tag, push, GitHub release, tap
make clean    # Remove build/ (the last release's ZIP and DMG too) and DerivedData; kill the dev process
```

Every `xcodebuild` the scripts run that can resolve packages passes `-packageAuthorizationProvider netrc`: Sparkle is public, and the default keychain provider can block on a prompt for github.com credentials. Do the same in any new invocation.

### Finish every change with `./run.sh`

`make dev` writes a new bundle into DerivedData and leaves the running process alone, so the menu bar keeps showing the binary that was last launched, and a finished change reads as not done. `./run.sh` closes that gap: it builds, kills the process running from this project's own Debug product path, and `open`s the new one. Run it after implementing anything and say that the running dev build carries the change. It never touches an installed copy: it kills by exact path, and the dev build has its own bundle id. Never go back to a bare `pkill -f MacStats`.

## Tests and snapshots

`MacStatsTests` is hosted by the Debug app, so the host shares the dev copy's bundle id `com.macstats.app.dev`. When `BuildInfo.isHostingTests` is true, `AppDelegate` returns right after setting `.accessory`: no status item, instance takeover, login item, preference write, updater or in-place watcher. Tests are therefore safe beside a running dev copy, and `TestHostLaunchTests` fails if Xcode stops setting the environment that check reads. Tests that touch preferences build `UserPreferencesManager(defaults:)` on a throwaway suite. The test target is macOS 14.0 because XCTest is; the app stays 13.0.

`SnapshotTests` render the popover, Settings and the status item from fixtures (`Preview Content/PreviewFixtures.swift`) in light and dark into `build/snapshots/` (gitignored), in a window that is never shown. Look at them with the Read tool after any UI change; they are how the UI is seen without screenshots. Offscreen, AppKit controls draw in their grey inactive style because the test host is never the active app.

`MacStats/` and `MacStatsTests/` are synchronized folders, so a file added there joins its target with no project edit. Anything in them that is not source or an asset catalog is copied into the bundle, so keep notes, scripts and generated output outside both. `MacStats/Info.plist` is the one exception, excluded from resources and merged into the generated plist. Only the app target sets `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`, which `build.sh` rewrites with a global sed.

## Dev and release builds side by side

The Debug configuration builds as `com.macstats.app.dev` (display name "MacStats Dev", an orange dot on the status item); only Release uses `com.macstats.app` ("MacStats"). `BuildInfo.isDevBuild` is the single check. A dev build never registers a login item (`SMAppService.mainApp` registers whichever bundle is running, and a DerivedData path stops existing the next time the build folder is cleaned), never starts the updater (it is usually ahead of the latest release), and never watches for in-place upgrades (`run.sh` replaces it on every build).

Only one copy of the release app should exist, in `/Applications`: extra copies under one bundle id show up twice in Spotlight and let a stale copy claim the login item. `build.sh` deletes and unregisters `build/export/MacStats.app` after packaging it (`--keep-export` opts out). Never leave a Release-config `.app` built by hand lying around. To check the machine:

```bash
mdfind "kMDItemCFBundleIdentifier == 'com.macstats.app'"
```

## Signing rules

`build.sh` re-signs the exported app to pin the designated requirement, and that re-sign MUST pass `--entitlements`: `codesign --force` replaces the signature wholesale, so omitting it ships an app with no entitlements at all (every release up to 0.1.4 did). It re-signs the main bundle only, never with `--deep`: Sparkle's nested helpers (Autoupdate, Updater.app, the XPC services) keep the Developer ID signature Xcode's export gave them, and the build stops before notarization if any nested executable is not signed by the team with a timestamp and hardened runtime. The build also fails if the shipped signature lacks the declared entitlements or carries debug-only `get-task-allow`. Release ZIPs are made with `ditto -c -k --sequesterRsrc --keepParent` from the stapled app; `zip` turns the framework's symlinks into copies and breaks `codesign --verify --strict`. Never change the pinned requirement or the release bundle id.

## Updates

Release builds update themselves with Sparkle 2, mandatorily and silently (owner decision 2026-12-05): no prompt, badge, menu item or setting, and none may be added. `SoftwareUpdater`, started from `AppDelegate`, forces automatic checks and downloads on at every launch, installs a downloaded update at once and relaunches, and never shows Sparkle UI; an update it cannot install unattended (no write access to the bundle's folder) is skipped and logged until the next launch. Just before installing it stops the in-place watcher, so the two relaunch paths cannot overlap. The `SU*` keys (feed `https://github.com/rakodev/mac-stats/releases/latest/download/appcast.xml`, daily checks) live in `MacStats/Info.plist`.

`SUPublicEDKey` must match the EdDSA key in the release machine's login keychain. Losing that key strands every installed copy, so it is backed up offline (DISTRIBUTION.md, "Updates (Sparkle)"). `sign_update` needs a one-time "Always Allow" on that keychain item, and again after a Sparkle upgrade changes the tool's binary; `build.sh release` triggers the prompt in preflight, before anything is built. It then signs the ZIP, verifies the signature and publishes `appcast.xml` beside it.

## An upgrade replaces the bundle under the running app

`brew upgrade --cask` moves the old bundle aside and the new one into the same path without quitting the app. Homebrew cannot see a menu bar app started as a login item, and `open` only activates the old process. So the app relaunches itself, and the cask backs it up:

- `AppInstallation.wasReplacedInPlace()` compares the executable's inode and code directory hash with the launch fingerprint. Both must differ, so an identical copy moved into place does not count, and an unreadable signature mid-upgrade reads as "not yet".
- `InPlaceUpdateWatcher` watches the folder holding the bundle with a kqueue source, with no polling. After a change it checks every 2 s for about 20 s, off the main thread.
- `relaunchAfterInPlaceUpdate` starts the new copy and quits only once it has finished launching. A copy that exits or hangs is ended, the old one stays, and it retries at most 3 times per change to the folder.
- The new copy's `terminateOtherInstances` (quit event, then SIGTERM, then `forceTerminate`) usually quits the old one first. It runs only after `MenuBarController` exists, so a copy that fails to start never leaves the user with no status item. SIGTERM is turned into `NSApp.terminate` so the cask's `signal:` shuts the app down in order.
- The cask's `uninstall quit:` and its post-install relaunch (end the old process by path, wait, `open`) come from the new cask, so they also reach users on older versions. It stays a legacy `postflight`: `postflight_steps` run inside Homebrew's sandbox, which denies `lsopen`, so they cannot start the new copy.

## Architecture

All source is in `MacStats/`. `SystemMonitor` samples on a timer and publishes `SystemStats`; `MenuBarController` turns samples and preference changes into the status item, the popover and the sampling needs.

- **`MacStatsApp.swift`**: `@main`. Its only scene is an empty `Settings` scene with its Cmd-, command removed, which opens no window. `AppDelegate` sets `.accessory`, returns early under a test host, starts `InPlaceUpdateWatcher` and `SoftwareUpdater`, creates the single `MenuBarController`, only then quits older copies, and re-registers the login item when `wantsLaunchAtLogin`.
- **`SystemMonitor.swift`**: `ObservableObject` publishing `currentStats`; main thread only. A `Timer` (`[weak self]`, 10% tolerance, `.common` modes so it runs while a menu is open) fires at the refresh interval. A private `Sampler` does every read on one serial `.utility` queue and keeps the last snapshot, so a skipped or failed reading keeps its previous value; snapshots are published on main in order. `updateRefreshInterval(_:)` is the only restart path: an unchanged interval does nothing, and a restart never samples within 1 s of the last full sample. `updateSamplingNeeds(_:)` skips temperature and battery on ticks unless each is shown in the menu bar or the popover is open, and reads one at once when it turns on. Pure maths is in `Monitoring/MetricMath.swift`.
  - CPU: `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` per core; `CPULoad.usage` takes per-core deltas with wrapping `UInt32` subtraction, (user + system + nice) over total. The first sample reads 0; a core-count change or a zero delta skips the sample.
  - Memory: Activity Monitor's Memory Used, (internal - purgeable + wired + compressed) pages x `vm_kernel_page_size`, over `physicalMemory`. Binary units.
  - Disk: total - `volumeAvailableCapacityForImportantUsage` of `/` (Finder's figure: purgeable counts as free), decimal units. It costs about 11 ms of CPU per read, so it is read at most once every 60 s.
  - Temperature: Apple Silicon IOHID PMU die sensors first (hottest `PMU tdie*`), then `SMCTemperatureReader` (Intel, prefers `TC0P`). SMC `sp78` is big-endian, `flt ` little-endian, and `SMCKeyData` must stay 80 bytes. `nil` when no sensor is available.
  - Battery: `IOPSCopyPowerSourcesInfo/List`, internal battery only; `nil` on desktops.
  - Thermal pressure: `ProcessInfo.thermalState`. Memory pressure: `kern.memorystatus_vm_pressure_level` each tick (1 normal, 2 warning, 4 critical). Uptime: time since boot from `kern.boottime`, matching `uptime`.
- **`MenuBarController.swift`**: owns the one `NSStatusItem` and its `StatusItemView` for the app's lifetime, the `NSPopover` (an `NSHostingController` whose `rootView` is replaced only while shown) and the Settings `NSWindow`. It is the only caller of `updateRefreshInterval` and `updateSamplingNeeds`. Left click toggles the popover; right click or Control-click opens Settings and Quit (`target = self`: the controller is not in the responder chain). Every popover close reaches `popoverDidClose`, which removes the global click monitor and drops the sampling needs. The Settings window is reused while open, refreshes the login item status in `windowDidBecomeKey`, and is released by `windowWillClose` dropping the reference. The app is `.accessory`, so `NSApp.activate(ignoringOtherApps:)` is needed or the window opens behind the frontmost app.
- **`MenuBarPopoverView.swift`**: the popover as a function of `PopoverContent` (stats, visible metrics, unit) and `PopoverActions` closures. 308 pt wide, SF Rounded: a header with the app icon, a `Mood` line and the gear; cards with meters for CPU, Memory, Disk and Temperature (the first three open Activity Monitor, with a chevron and hover highlight); a 2x2 grid of pills for Battery, Thermal, Memory Pressure and Uptime. Every row at full strength.
- **`SettingsView.swift`**: a grouped `Form` bound to `UserPreferencesManager`, with a live preview of the real `StatusItemView` fed sample values. The last visible metric's switch is disabled with a hint. Version footer with a Dev/Release badge.
- **`StatusItemView.swift`**: custom `NSView`, one slot per metric sized for that metric's widest value (`widestValues(for:)`), values right-aligned in monospaced digits; `.compact` draws an SF Symbol beside the value, `.vertical` the short label above it. Optional 2 pt micro-bars, amber or coral values while `highlightsHighValues` is on, the dev dot. `update(metrics:format:highlightsHighValues:showsMicroBars:)` redraws only when what is drawn changed; the controller resizes only when `width(for:kinds:)` changes. VoiceOver reads it as "MacStats, CPU 12%, ...".
- **`MetricKind.swift`**: the eight metrics in menu bar order: title, short label, symbol, defaults key, default visibility. Everything that lists metrics iterates it.
- **`MetricStyle.swift`**: `MetricLevel` (CPU, Memory and Disk amber from 80% and coral from 90%; temperature from 85 and 95 °C; battery only while draining, at 20% and 10%, so a full battery never looks alarming; pressures warning or serious amber, critical coral), `SystemStats.level(of:)`, `fraction(of:)`, `symbolName(for:)`, `Mood`, and the shared `MetricChip` and `Meter` views. Colours live in `Assets.xcassets/Palette` with Any/Dark variants (one per metric plus LevelWarning, LevelCritical, ChipInk, CardFill); the four headline pastels match the app icon (`scripts/make-app-icon.swift`). Never hard-code a colour.
- **`UserPreferences.swift`**: `UserPreferencesManager`, `DisplayFormat`, `RefreshInterval`, `TemperatureUnit`, and `LoginItem` (the `SMAppService.mainApp` wrapper: one serial queue, never registers from a dev build).
- **`AppInstallation.swift`**, **`SoftwareUpdater.swift`**: the two relaunch paths above. **`ActivityMonitor.swift`**: see below. **`BuildInfo.swift`**: build channel, version, `isDevBuild`, `isHostingTests`.

### Key types and preferences

- `MetricKind`: CPU, Memory and Disk visible by default. Its `defaultsKey`s are the keys earlier versions wrote (`showCPU` ... `showUptime`); renaming one resets that setting for existing users, and a test pins them.
- `DisplayFormat`: `.compact` and `.vertical` (default), stored as "Compact"/"Vertical". `RefreshInterval`: 1, 2 (default), 5, 10 s; an unknown stored value reads as 2 s. `TemperatureUnit`: `.celsius` (default) and `.fahrenheit`; sampling stays Celsius, "44°" in the menu bar and "44 °C" in the popover.
- `highlightsHighValues` (key `highlightHighValues`, default on) and `showsMicroBars` (key `showMicroBars`, default off).
- `SamplingNeeds` (in `SystemMonitor.swift`): whether temperature and battery are read.

`UserPreferencesManager.shared` is the only store: each `@Published` value persists in `didSet`, and visibility goes through `setVisible(_:_:)`, which refuses to hide the last visible metric and writes only the changed key. Views bind to it directly; side effects live only in `MenuBarController`'s sinks: the interval sink is the single `updateRefreshInterval` call (it also applies the stored value at launch), and one deferred sink for format, unit, visibility and the two display switches refreshes the status item, the open popover and the sampling needs. `@Published` emits in `willSet`, so a sink uses the value it is handed or defers before reading the store. Launch at login: `launchAtLogin` mirrors `SMAppService.mainApp.status`, `wantsLaunchAtLogin` is the stored choice (on for a fresh install).

## Activity Monitor

Clicking CPU, Memory or Disk in the popover opens Activity Monitor with `NSWorkspace.openApplication` and returns at once. Activity Monitor has no scripting dictionary (`sdef` fails), so its tab cannot be chosen: never add AppleScript back for it, which only blocked the main thread on a script that always failed. The Apple-events entitlement and usage string that served it are now unused (a P2 in `docs/BACKLOG.md`).

## Product scope (goals and non-goals)

Keep the feature set minimal. In scope: CPU %, Memory %, single-volume Disk %, optional CPU temperature, Battery %, Thermal Pressure, Memory Pressure and Uptime in the menu bar, plus the detail popover and lightweight settings.

Out of scope (do not add without a strong, validated reason): per-process breakdowns, GPU or network metrics, disk IO or per-volume panels, historical charts or logging, extra windows. When asked for broader metrics, confirm alignment with this minimal scope first.

## Performance and correctness constraints

- Do not sample more often than 1 s. Keep sampling and formatting off the main thread; only update UI on the main thread.
- Never reset the stored CPU ticks unexpectedly; the delta depends on them.
- Do not enumerate processes. Root volume only, and the expensive free-space read at most once a minute.
- Temperature is best-effort; keep it optional, tolerate `nil`, and never require privileged tools like `powermetrics`.
- Memory is Activity Monitor's Memory Used. Do not switch back to `active`: it includes file cache and leaves out inactive app pages, so the % drifts after file I/O. Re-validate after macOS updates.
- No timers, polling or animation at idle: the status item redraws only when its text changes, and popover animations are value-driven (and available on macOS 13: no `.smooth`).
- Keep enums exhaustive with switch statements, and watch menu bar width before adding text.

## Verification

After a change: `make test` passes; look at the snapshot PNGs for any UI change; `./run.sh` and check the status item updates, settings persist across a relaunch, and values track Activity Monitor's Memory Used, Finder's Get Info on Macintosh HD and `uptime`. Under load, compare CPU at 1 s refresh with a CPU-heavy task. For temperature, the popover shows a sensor value or a stable "Unavailable".

## Release and distribution

`./build.sh release --version=X.Y.Z --notes="..."` (fzf only without `--version=`) checks everything before changing anything: a clean tree (refused, never auto-committed), `main` current with origin, gh, the Developer ID identity, the `MacClipboard-Notarize` notarization profile (shared with the sibling app), create-dmg, Sparkle's tools and a keychain key matching `SUPublicEDKey`, `../homebrew-tap` on its default branch and current with the noreply identity, an unused tag, and passing tests. The version bump stays in the working tree while the app and DMG are built, notarized, stapled and validated and the ZIP is signed for Sparkle. Only then does it commit the bump, push `main` and the tag together, publish the GitHub release (ZIP, DMG, `appcast.xml`), and commit and push just `Casks/macstats.rb` in the tap. A failure before the bump commit restores `project.pbxproj`, leaving nothing committed or pushed. Release notes live in GitHub Releases; there is no CHANGELOG. See `DISTRIBUTION.md`.

## Task tracking

Track product and engineering work in `docs/`:

- `docs/BACKLOG.md` - committed, actionable tasks (priority P0/P1/P2, evidence, acceptance criteria, verification).
- `docs/FOLLOWUPS.md` - lower-confidence ideas not yet ready for the backlog.
- `docs/BACKLOG_ARCHIVE.md` - completed tasks with date, summary, and verification used.

Add actionable issues found during work to `BACKLOG.md`, softer ideas to `FOLLOWUPS.md`, and move items to `BACKLOG_ARCHIVE.md` when done.
