# MacStats Backlog

This backlog is for committed, actionable improvements to MacStats: correctness fixes, reliability or performance work, focused usability improvements, maintainability tasks, and test coverage that keeps the lightweight menu bar app accurate and low overhead.

Completed items should move to `BACKLOG_ARCHIVE.md` with the completion date, a short summary of what changed, and the verification used. Typical verification for this Swift/Xcode project includes `make dev`, `make build`, targeted Xcode builds, and manual menu bar workflows such as checking CPU, Memory, Disk display, settings persistence, and Activity Monitor integration.

Priority meanings:

- `P0`: correctness, data loss, security/privacy, crashes, broken core workflows
- `P1`: important usability, reliability, maintainability, performance, missing tests
- `P2`: polish, cleanup, documentation, nice-to-have improvements

## Priority Tasks

### P1 - Hand updates to Sparkle in the cask from the release after 0.2.0

- Area: `Casks/macstats.rb` in `rakodev/homebrew-tap`.
- Evidence: 0.2.0 is the first release with Sparkle, so its cask deliberately has no `auto_updates true`: a plain `brew upgrade` must still carry 0.1.x installs to 0.2.0. Once installs update themselves, a plain `brew upgrade` reinstalls the same version over a Sparkle-updated copy and relaunches it for nothing. The cask also keeps a legacy `postflight` (relaunch after upgrade), which `brew style` flags and Homebrew 7 warns about: `postflight_steps` run inside Homebrew's sandbox, which denies `lsopen`, so they cannot start the new copy (reproduced 2026-12-05 with a throwaway app).
- Acceptance criteria:
  - The cask in the first release after 0.2.0 declares `auto_updates true`.
  - The `postflight` relaunch is dropped in the same edit, since Sparkle and the in-app relaunch cover it; `brew style` is then clean.
- Verification: `brew style` on the cask; `brew outdated --cask` no longer lists macstats after a Sparkle update.

### P2 - Drop the Apple-events entitlement nothing uses any more

- Area: `MacStats.entitlements`, `INFOPLIST_KEY_NSAppleEventsUsageDescription` (both configurations), the entitlement check in `build.sh`, `BuildInfo.swift`'s doc comment, `DISTRIBUTION.md`.
- Evidence: the only Apple event the app sent was the Activity Monitor tab switch, removed on 2026-12-05 because Activity Monitor has no scripting dictionary (`sdef` fails with -192, and the script failed with -2753 whether or not Automation was granted). The usage string still promises "on the matching tab". The instance takeover's `NSRunningApplication.terminate()` sends a quit event; whether that needs the entitlement under the hardened runtime is unchecked, and its SIGTERM fallback ends the old copy either way.
- Acceptance criteria:
  - The entitlement and usage string are removed, or kept with an accurate string if the quit event needs them.
  - `build.sh`'s entitlement check follows the file.
- Verification: a Release re-sign carries exactly the declared entitlements; starting a second copy still ends the older one.

Backlog items should use this format:

```markdown
### P<0-2> - Task title

- Area: Affected file, module, feature, or behavior.
- Evidence: What shows this is a real issue or useful improvement.
- Acceptance criteria:
  - Concrete condition that must be true when complete.
  - Include tests, docs, or manual checks when appropriate.
- Verification: Build, test, lint, or manual workflow that should prove the task is done.
```