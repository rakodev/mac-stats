# MacStats Backlog

This backlog is for committed, actionable improvements to MacStats: correctness fixes, reliability or performance work, focused usability improvements, maintainability tasks, and test coverage that keeps the lightweight menu bar app accurate and low overhead.

Completed items should move to `BACKLOG_ARCHIVE.md` with the completion date, a short summary of what changed, and the verification used. Typical verification for this Swift/Xcode project includes `make dev`, `make build`, targeted Xcode builds, and manual menu bar workflows such as checking CPU, Memory, Disk display, settings persistence, and Activity Monitor integration.

Priority meanings:

- `P0`: correctness, data loss, security/privacy, crashes, broken core workflows
- `P1`: important usability, reliability, maintainability, performance, missing tests
- `P2`: polish, cleanup, documentation, nice-to-have improvements

## Priority Tasks

### P1 - Hand updates to Sparkle in the cask once 0.1.x installs have moved on

- Area: `Casks/macstats.rb` in `rakodev/homebrew-tap`. A tap commit only: no app release is needed.
- Evidence: Sparkle has updated installs since 0.2.0, so a plain `brew upgrade` now reinstalls the version Sparkle already installed and relaunches the app for nothing. But a plain `brew upgrade` skips every cask that declares `auto_updates true`, and 0.1.x has no updater, so adding it while installs are still on 0.1.x leaves them there for good (only `brew upgrade --cask macstats` or `--greedy` would move them). 0.2.0 shipped on 2026-12-05, so on that day essentially every install was on 0.1.x. The cask also keeps a legacy `postflight` relaunch, which `brew style` flags and which 0.1.x needs: it has no in-app relaunch after an in-place upgrade. It stays a `postflight` because `postflight_steps` run in Homebrew's sandbox, which denies `lsopen` (reproduced 2026-12-05 with a throwaway app).
- Acceptance criteria:
  - Not before 2027-01-05, a month after 0.2.0, unless the owner picks another date.
  - The cask declares `auto_updates true`, and the `postflight` relaunch is dropped in the same edit; `brew style` is then clean.
- Verification: `brew style` on the cask; `brew outdated --cask` no longer lists macstats after a Sparkle update.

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