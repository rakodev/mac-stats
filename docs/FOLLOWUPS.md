# MacStats Follow-Ups

Follow-ups are ideas worth revisiting later, but not committed backlog work yet. They may need user demand, clearer evidence, a narrower scope, or validation that they still fit MacStats' minimal CPU, Memory, and Disk menu bar focus.

Promote an item to `BACKLOG.md` only when it has a clear problem statement, priority, evidence, and acceptance criteria.

## Future Improvements

- [ ] Open Activity Monitor on the tab that was clicked.
  - Why later: Activity Monitor has no scripting dictionary, so since 2026-12-05 a click only brings it forward on the tab it last showed. The two ways to choose the tab both cost more than they give: writing its private `SelectedTab` preference before a cold launch (writes another app's preferences, and does nothing when it is already running) or clicking the tab through System Events (needs Accessibility). Also unverified: whether macOS 14+ lets an inactive menu bar app bring Activity Monitor to the front when it is already running behind another app.
- [ ] Minimal notification when memory or disk crosses a threshold.
  - Why later: The existing project guide identifies threshold notifications as a possible extension point, but useful defaults, notification preferences, and low-overhead behavior need product validation before this becomes committed work.
- [ ] Build and run the tests on GitHub Actions for every push.
  - Why later: the owner has not asked for CI. The test target exists since 0.2.0 and runs in about 10 s; macOS runners are free for public repositories.
- [ ] Check CPU temperature on M3 and M4 Macs.
  - Why later: the Apple Silicon reader only looks for `PMU tdie*` HID sensors (`SystemMonitor.swift`, `product.hasPrefix("PMU tdie")`), and the SMC fallback only knows Intel keys (`temperatureSensors`). Whether M3 and M4 expose those sensors cannot be checked without the hardware.
- [ ] Move the status item from the deprecated `NSStatusItem.view` to `statusItem.button`.
  - Why later: the button brings the system's pressed highlight and accessibility, but `StatusItemView`'s fixed-offset drawing would need re-hosting and re-measuring; revisit when the custom view hits a limit.
- [ ] Turn on Swift 6 strict concurrency checking.
  - Why later: it would catch races like the old sampling one at compile time, but it touches every file. Since 0.2.0 the threading is explicit (one serial sampling queue, `@MainActor` UI and updater), which makes it a smaller job than it was.
