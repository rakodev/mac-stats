# MacStats Follow-Ups

Follow-ups are ideas worth revisiting later, but not committed backlog work yet. They may need user demand, clearer evidence, a narrower scope, or validation that they still fit MacStats' minimal CPU, Memory, and Disk menu bar focus.

Promote an item to `BACKLOG.md` only when it has a clear problem statement, priority, evidence, and acceptance criteria.

## Future Improvements

- [ ] Open Activity Monitor on the tab that was clicked.
  - Why later: Activity Monitor has no scripting dictionary, so since 2026-12-05 a click only brings it forward on the tab it last showed. The two ways to choose the tab both cost more than they give: writing its private `SelectedTab` preference before a cold launch (writes another app's preferences, and does nothing when it is already running) or clicking the tab through System Events (needs Accessibility). Also unverified: whether macOS 14+ lets an inactive menu bar app bring Activity Monitor to the front when it is already running behind another app.
- [ ] Minimal notification when memory or disk crosses a threshold.
  - Why later: The existing project guide identifies threshold notifications as a possible extension point, but useful defaults, notification preferences, and low-overhead behavior need product validation before this becomes committed work.
- [ ] Build and run the tests on GitHub Actions for every push.
  - Why later: it needs the test target P1 in `BACKLOG.md` first, and the owner has not asked for CI; macOS runners are free for public repositories.
- [ ] Check CPU temperature on M3 and M4 Macs.
  - Why later: the Apple Silicon reader only looks for `PMU tdie*` HID sensors (`SystemMonitor.swift:473-474`), and the SMC fallback only knows Intel keys (`:582-587`) and decodes `flt ` big-endian (`:684-690`), where other monitors read Apple Silicon SMC floats little-endian. Whether M3 and M4 expose those sensors cannot be checked without the hardware.
- [ ] Move the status item from the deprecated `NSStatusItem.view` to `statusItem.button`.
  - Why later: the button brings the system's pressed highlight and accessibility, but `StatusItemView`'s fixed-offset drawing would need re-hosting and re-measuring; revisit if the menu bar redesign in `BACKLOG.md` hits a limit of the custom view.
- [ ] Turn on Swift 6 strict concurrency checking.
  - Why later: it would catch races like the sampling one at compile time, but it touches every file; it is easier after the sampling P1 in `BACKLOG.md` makes the threading explicit.
- [ ] Switch the project to Xcode 16 synchronized folders.
  - Why later: every new file needs a hand-edited `project.pbxproj` entry (some already use hand-made IDs, `project.pbxproj:18-19` and `:33-34`), which a test target multiplies; it needs Xcode 16 or later, while the README says 15.
- [ ] Code-sign the release DMG like MacClipboard does.
  - Why later: the app inside is signed, notarized and stapled, and the DMG itself is notarized and stapled, so Gatekeeper already accepts it; signing the image only adds a signature check on the container. Small `build.sh` change, best done with a release in hand to verify.
