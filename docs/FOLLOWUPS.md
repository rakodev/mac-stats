# MacStats Follow-Ups

Follow-ups are ideas worth revisiting later, but not committed backlog work yet. They may need user demand, clearer evidence, a narrower scope, or validation that they still fit MacStats' minimal CPU, Memory, and Disk menu bar focus.

Promote an item to `BACKLOG.md` only when it has a clear problem statement, priority, evidence, and acceptance criteria.

## Future Improvements

- [ ] Verify the Activity Monitor integration by hand on a machine that has never granted the permission, and decide whether a refusal deserves more than the silent fallback.
  - Why later: the code now logs the AppleScript error and opens Activity Monitor without scripting, so the click always does something, but the first-use consent prompt and the refusal path have only been reasoned about, not clicked through. Worth doing before the next release.
- [ ] Give the dev build a visible marker in the status item.
  - Why later: a dev build now has its own bundle id, but it draws exactly the same numbers in the menu bar as the installed copy, so two identical status items are indistinguishable. The sibling MacClipboard app solves this with a filled icon and a build badge; here it would mean touching the status item drawing code, which is layout sensitive.

- [ ] Minimal notification when memory or disk crosses a threshold.
  - Why later: The existing project guide identifies threshold notifications as a possible extension point, but useful defaults, notification preferences, and low-overhead behavior need product validation before this becomes committed work.
- [ ] Optional toggle to hide disk in width-sensitive menu bars.
  - Why later: The existing project guide says to add this only if strongly requested; there is not yet clear evidence that disk display width is a recurring user problem.