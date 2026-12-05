# App Icon

MacStats' icon is three pastel bars on a green rounded square, drawn in code by
`scripts/make-app-icon.swift` and checked in as PNGs under
`MacStats/Assets.xcassets/AppIcon.appiconset/`. A normal build uses the checked-in PNGs and needs
nothing from this file.

```bash
./scripts/make-app-icon.swift    # redraws every size and rewrites Contents.json
make dev && ./run.sh             # the running app only picks it up after a rebuild
```

## Why it is drawn rather than exported

The icon is a few rectangles, so a hundred lines of Core Graphics is a smaller thing to maintain
than a binary nobody can diff, and it makes the colours and the proportions reviewable in a pull
request. Three decisions in it are not taste:

- **No SF Symbol.** They are licensed for use in an app's interface and explicitly not in app
  icons. The menu bar item keeps using `cpu`, `memorychip` and the rest, which is the use the
  licence allows.
- **Every size is drawn, not resampled from 1024.** A resampled 16 point icon is a soft grey
  square, and 16 points is what a menu bar app is most often seen at: in a Spotlight row, in the
  Login Items list, and in another app's list of what is in the menu bar.
- **Apple's grid.** The rounded square is the middle 824 points of a 1024 point canvas with a
  corner radius of 185.4. Getting those proportions wrong is what makes an icon look a size too big
  or too small beside its neighbours in the Dock.

Bars rather than a CPU chip or a gauge for the same reason: at 16 points, three blocks of
different heights still say "readings", where a chip's pins are one grey smudge.

## Changing it

Edit `Palette` for the colours or `drawBars` for the shape, re-run the script, and look at the
small sizes before the large one. The tallest bar plus the baseline has to leave a margin at the
top of the body, or the bar runs off the rounded square and is cut flat by the canvas.

The bars are CPU, Memory and Disk in the popover's colours: peach `#FFAD85`, mint `#6FD6AE` and
sky `#7CC3F5`, so a change to one belongs in the other. Mint and sky are close to the green in
value, so each bar carries a thin dark-green ring, never thinner than 0.8 px; without it they
melt into the body at 16 points.

A release build compiles the catalog into `Assets.car` and writes `AppIcon.icns`, so after
`./build.sh` the shipped app carries it with no further step. To check any build:

```bash
/usr/libexec/PlistBuddy -c "Print :CFBundleIconName" <app>/Contents/Info.plist   # AppIcon
```
