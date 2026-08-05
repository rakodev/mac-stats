# MacStats Backlog Archive

Completed backlog tasks move here from `BACKLOG.md`. Keep newest completions at the top so recent product and engineering decisions are easy to review.

Archive entries should use this format:

```markdown
### YYYY-MM-DD - Task title

- Source: P0/P1/P2 from `BACKLOG.md`
- Summary: What changed and why.
- Verification: Build, test, lint, or manual check used.
```

## Completed Tasks

### 2026-08-05 - Stop dev builds and stray copies colliding with the installed app

- Source: Audit prompted by the same class of failure in the sibling MacClipboard app (an Accessibility grant that read as enabled while macOS refused the running copy, caused by several copies sharing one bundle id).
- Summary: MacStats had the same collisions, plus one proven signing defect. `codesign -d --entitlements -` on the installed 0.1.4 printed nothing at all: `build.sh` re-signed the exported app with `codesign --force` and no `--entitlements`, so every release shipped with its entitlements wiped. Fixed by passing `--entitlements` and failing the build if the shipped signature is missing them or carries debug-only `get-task-allow`. The Debug configuration shared the release bundle id `com.macstats.app`, so a dev run competed with the installed app for the Automation grant that drives Activity Monitor, and `SMAppService.mainApp.register()` from a dev build handed macOS a DerivedData path to launch at every login; Debug now builds as `com.macstats.app.dev` with display name "Mac Stats Dev", and login item registration is skipped for dev builds entirely (new `BuildInfo`). The upgrade path also forced `launchAtLogin = true` on every version change, overriding anyone who had deliberately switched it off; it now only repairs the registration when the preference is already on. Added `com.apple.security.automation.apple-events` to the entitlements and an `NSAppleEventsUsageDescription` string, which macOS shows when the popover first asks to control Activity Monitor. The three Activity Monitor helpers discarded their AppleScript error, so a refused or failed scripting command made the click silently do nothing; they now share one implementation that logs the error and falls back to opening Activity Monitor without scripting. Nothing prevented two instances running at once, so added the newest-wins instance takeover (quit event, then SIGTERM, then `forceTerminate`) and a SIGTERM handler, since the Homebrew cask stops the app with `uninstall signal: ["TERM", ...]` and the default disposition killed it outright. `run.sh` and `make clean` ran a bare `pkill -f MacStats`, which killed the user's installed release copy; both now target the dev build path only. `build.sh` unregisters and deletes `build/export/MacStats.app` after packaging it into the ZIP and DMG, since that copy was itself a registered duplicate (`--keep-export` opts out).
- Verification: `xcodebuild build` Debug and Release (both succeeded); `bash -n build.sh run.sh` and `make -n clean`; re-signed a Release build with the exact command `build.sh` now runs and confirmed the shipped signature carries `com.apple.security.automation.apple-events` with no `get-task-allow`, and that the pinned designated requirement is unchanged; `./run.sh` with the installed release copy running left that copy alive (pid unchanged) where the old `pkill` would have killed it, and the dev build launched as `com.macstats.app.dev` / "Mac Stats Dev" with the usage string present. Not yet exercised by hand: the Activity Monitor consent prompt and the fallback path, which need a click in the popover (see FOLLOWUPS).