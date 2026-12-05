# MacStats 📊

Lightweight macOS menu bar app showing real-time CPU, Memory, Disk, and optional system health metrics. Built to be simple, accurate, and low overhead.

## Screenshots

All eight metrics in the menu bar, with high values coloured:

![MacStats menu bar with all eight metrics, high values in amber](docs/assets/images/all-stats.png)

The popover, opened by clicking the menu bar item:

![MacStats popover with CPU, Memory, Disk and Temperature cards](docs/assets/images/all-stats-details.png)

Settings, with a live preview of the menu bar item:

![MacStats Settings window](docs/assets/images/settings.png)

## Why
You shouldn’t need a heavy multi‑window monitor just to glance at CPU and memory. MacStats gives you the essentials in the menu bar with optional detail on click.

## Key Features

* Live CPU %, Memory %, Disk % (main volume), and optional CPU temperature with matching SF Symbol icons in the menu bar
* Choose exactly which stats appear in the menu bar; CPU, Memory, and Disk are on by default, while Temperature, Battery, Thermal Pressure, Memory Pressure, and Uptime are opt-in
* High values stand out: CPU, Memory and Disk turn amber from 80% and coral from 90%, temperature from 85 °C and 95 °C, in the popover and (a setting, on by default) in the menu bar; optional micro-bars under each value
* Two display formats (Compact, Vertical) - both can include any enabled metrics
* Click CPU, Memory, or Disk in the popover to open Activity Monitor
* Configurable refresh interval (1s / 2s / 5s / 10s)
* Numbers that match the system: Memory is Activity Monitor's Memory Used, Disk counts purgeable space as free as Finder does, Uptime is time since boot
* SwiftUI native UI, minimal footprint, universal binary (Apple Silicon + Intel)
* Updates itself silently in the background (from 0.2.0)

## Installation

### Homebrew (Recommended)

```bash
brew tap rakodev/tap
brew install --cask macstats
```

Or in one command:

```bash
brew install --cask rakodev/tap/macstats
```

### Direct Download

Download the latest release from [GitHub Releases](https://github.com/rakodev/mac-stats/releases):

1. Download `MacStats-Installer.dmg` (or `MacStats.zip`)
2. Open the DMG and drag MacStats to Applications
3. Launch MacStats from Applications or Spotlight

## Quick Start

The status item appears in the menu bar. Left-click it for the detail popover; right-click for Settings and Quit. Settings also opens from the gear button in the popover, in its own window. Use its metric switches to choose exactly which stats are shown in the menu bar. CPU, Memory, and Disk start enabled; Temperature, Battery, Thermal Pressure, Memory Pressure, and Uptime start disabled.

## Display Formats

Compact keeps things tight with icons beside values. Vertical stacks short labels above values.

## Settings

Stored in `UserDefaults` and kept across relaunches: display format, refresh interval, temperature unit, which metrics are shown, and launch at login.

## Activity Monitor Integration

* Click CPU in the popover → Opens Activity Monitor on the CPU tab
* Click Memory in the popover → Opens Activity Monitor on the Memory tab
* Click Disk in the popover → Opens Activity Monitor on the Disk tab

If Activity Monitor isn’t running it is launched. The first click asks for permission to control Activity Monitor (System Settings → Privacy & Security → Automation).

## Requirements

macOS 13.0+ to run; Xcode 16+ to build.

## Build From Source

```bash
git clone https://github.com/rakodev/mac-stats.git
cd mac-stats
make run       # build and launch the dev app ("MacStats Dev", its own bundle id, beside an installed copy)
make test      # run the unit tests
make build     # release build: signed, notarized, ZIP + DMG in build/
make release   # preflight, build, notarize, validate, then tag, GitHub release and Homebrew update
```

See [DISTRIBUTION.md](DISTRIBUTION.md) for signing, notarization and the release flow.

## Update

From 0.2.0 on, MacStats keeps itself up to date automatically: it checks for new versions with [Sparkle](https://sparkle-project.org), installs them silently and relaunches. There is nothing to click.

Copies older than 0.2.0 have no updater, so they need one manual update to get there:

```bash
brew upgrade --cask macstats
```

If you installed from a direct download, download the latest DMG from [GitHub Releases](https://github.com/rakodev/mac-stats/releases) once and replace the app in your Applications folder.

## Uninstall

If installed via Homebrew:

```bash
brew uninstall --cask macstats
```

If installed manually, quit the app and run:

```bash
rm -rf /Applications/MacStats.app
defaults delete com.macstats.app 2>/dev/null || true
```

## Project Structure

```text
MacStats/          App sources (SwiftUI + AppKit)
MacStatsTests/     Unit tests (make test)
build.sh           Release build, notarization and publishing
DISTRIBUTION.md    Signing, notarization and the release flow
```

[CLAUDE.md](CLAUDE.md) describes each source file and the architecture.

## Technical Notes

CPU: Derived via `host_processor_info` diffing ticks between samples.  
Memory: App memory (active + wired + compressed) vs total physical for Activity Monitor alignment.  
Disk: Main volume used = total − free (FileManager attributes) with % + thresholds (80/90%).  
Temperature: On Apple Silicon, hottest PMU CPU die sensor from IOHID. On Intel, first available AppleSMC CPU sensor, preferring CPU proximity.  
Battery: Internal battery percentage and charging/plugged-in state via IOKit power sources.  
Thermal Pressure: `ProcessInfo.processInfo.thermalState`.  
Memory Pressure: Dispatch memory pressure events, shown as Normal/Warning/Critical.  
Uptime: `ProcessInfo.processInfo.systemUptime`.  
Refresh: a `Timer` at the selected interval; sampling runs off the main thread.  
UI: a custom `NSView` draws the menu bar item; the popover and Settings window are SwiftUI.

## Goals

* Stay tiny (< a few MB, negligible runtime CPU)
* One dependency, Sparkle, for updates; nothing else
* Fast sample + format + paint cycle
* Clear, glanceable text first; extra detail optional

## Non‑Goals

* Process-level breakdowns
* GPU metrics
* Network, disk IO, or per-volume panels (only a single aggregate disk % is shown)

## Contributing

Small focused PRs welcome (bugfixes, accuracy improvements, energy efficiency). Avoid feature creep that bloats memory/CPU.

## License

MIT. See [LICENSE](LICENSE).

---
Made with ❤️ to keep your Mac calm.
