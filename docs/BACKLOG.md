# MacStats Backlog

This backlog is for committed, actionable improvements to MacStats: correctness fixes, reliability or performance work, focused usability improvements, maintainability tasks, and test coverage that keeps the lightweight menu bar app accurate and low overhead.

Completed items should move to `BACKLOG_ARCHIVE.md` with the completion date, a short summary of what changed, and the verification used. Typical verification for this Swift/Xcode project includes `make dev`, `make build`, targeted Xcode builds, and manual menu bar workflows such as checking CPU, Memory, Disk display, settings persistence, and Activity Monitor integration.

Priority meanings:

- `P0`: correctness, data loss, security/privacy, crashes, broken core workflows
- `P1`: important usability, reliability, maintainability, performance, missing tests
- `P2`: polish, cleanup, documentation, nice-to-have improvements

## Priority Tasks

### P0 - A Homebrew upgrade leaves the old version running

- Area: `MacStatsApp.swift` (`AppDelegate`), a new install/fingerprint helper alongside `BuildInfo`, and `Casks/macstats.rb` in `rakodev/homebrew-tap`. The sibling MacClipboard has already solved this; port `AppInstallation.wasReplacedInPlace()`, `relaunchAfterInPlaceUpdate()`, and its cask stanzas rather than designing something new.
- Evidence: Observed end to end on 2026-08-09 upgrading 0.1.5 to 0.1.6. After `brew upgrade --cask macstats` reported success, the menu bar still drew the 0.1.5 popover. `/Applications/MacStats.app` was 0.1.6 on disk, but the live process was still executing the replaced binary: `lsof` gave the running image as inode 81221234 while the same path had become inode 82586768. `brew upgrade --cask` moves the old bundle aside and moves the new one into the same path without quitting the app, so the process survives its own bundle being swapped and keeps running old code until the user happens to restart it or reboots. Both existing mitigations no-opped:
  - `uninstall signal: ["TERM", "com.macstats.app"]` was already present in the 0.1.5 cask, which is the one in force during that upgrade, and it never fired. Homebrew decides whether the app is running with a JXA `Application(id).running()` call (needs Automation consent for whichever terminal ran `brew`) and with `launchctl` labels, and neither reports a menu bar app started as a login item. The upgrade output has no quit or signal line at all, going straight from "Backing up App" to "Removing App" to "Moving App".
  - The cask's `postflight` runs a bare `open -a /Applications/MacStats.app`. With the old process alive, macOS activates that process instead of launching the new bundle, so the relaunch the postflight is supposed to provide never happens.
  - `AppDelegate.terminateOtherInstances()` does not help: it only runs when a new instance launches, and after an in-place upgrade no new instance ever launches.
- Acceptance criteria:
  - After `brew upgrade --cask macstats` on a copy that was started as a login item and left running, the running process is the new version within a few seconds, with no user action and no reboot.
  - Detection compares both the running executable's inode and its code directory hash against a fingerprint taken at launch, and requires both to differ, so copying an identical build into place does not trigger a relaunch and an unreadable signature mid-upgrade reads as "not yet" rather than as replaced.
  - The new copy is confirmed up before the old one quits, so a failed launch can never leave the user with no status item.
  - Dev builds are excluded: `run.sh` replaces the dev bundle on every build and restarts it itself.
  - The cask gains `uninstall quit:` ahead of `signal:`, and its `postflight` ends the old process by executable path and waits for it to exit before `open`, matching `macclipboard.rb`. Note the split: `uninstall` comes from the old cask so it cannot reach users already on an older version, while `postflight` comes from the new cask and can, which is why the in-app detection is the load-bearing half.
  - `CLAUDE.md` gains a section describing this, as MacClipboard's does, so the next person does not have to rediscover why a relaunch is needed.
- Verification: install the current release, launch it as a login item, leave it running, publish a test release and `brew upgrade --cask macstats`, then confirm the running process's inode matches the new binary on disk without touching the app. Confirm an identical rebuild copied into place does not cause a relaunch loop. Confirm `./run.sh` still replaces and restarts the dev build normally and that the dev build never self-relaunches. Confirm the status item and popover survive the automatic relaunch and that launch at login is still registered afterwards.

Backlog items should use this format:

```markdown
### P1 - Task title

- Area: Affected file, module, feature, or behavior.
- Evidence: What shows this is a real issue or useful improvement.
- Acceptance criteria:
  - Concrete condition that must be true when complete.
  - Include tests, docs, or manual checks when appropriate.
- Verification: Build, test, lint, or manual workflow that should prove the task is done.
```