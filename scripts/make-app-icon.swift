#!/usr/bin/env swift

// Draws MacStats' app icon and writes every size Xcode's asset catalog asks for.
//
// Why the icon is drawn in code rather than exported from a design tool: it is three bars on a
// rounded square, and a hundred lines of Core Graphics is a smaller thing to maintain than a
// binary nobody can diff. Re-run it to change the colours or the shape; the PNGs it writes are
// checked in, so a normal build never needs Swift on the path.
//
// **No SF Symbol is used here, deliberately.** SF Symbols are licensed for use *in* an app's
// interface and explicitly not in app icons, so the bars are drawn by hand. The menu bar item
// keeps using `cpu`, `memorychip` and the rest, which is exactly the use the licence allows.
//
// Usage: ./scripts/make-app-icon.swift

import AppKit
import Foundation

// MARK: - The design

/// The rounded square every macOS icon sits on.
///
/// Apple's grid for a macOS app icon puts the body in the middle 824 points of a 1024 point canvas
/// with a corner radius of 185.4, so the numbers below are those proportions rather than taste.
/// Getting them wrong is what makes an icon look a size too big or too small beside its neighbours
/// in the Dock.
enum Grid {
    static let bodyFraction: CGFloat = 824.0 / 1024.0
    static let cornerFraction: CGFloat = 185.4 / 824.0
}

/// Green, for the reason the sibling app on this Mac (MacClipboard) is blue: two menu bar apps
/// whose icons are twenty points wide have to be told apart by colour before anything else.
enum Palette {
    static let top = NSColor(srgbRed: 0.29, green: 0.82, blue: 0.51, alpha: 1)
    static let bottom = NSColor(srgbRed: 0.06, green: 0.55, blue: 0.42, alpha: 1)
    // Must match the popover's CPU, Memory and Disk colours, in the order the bars are drawn.
    static let bars = [hex(0xFFAD85), hex(0x6FD6AE), hex(0x7CC3F5)]
    static let outline = NSColor(srgbRed: 0, green: 0.16, blue: 0.12, alpha: 0.55)

    private static func hex(_ value: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// The background gradient, painted over the whole rounded square.
func makeGradient() -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        colors: [Palette.top.cgColor, Palette.bottom.cgColor] as CFArray,
        locations: [0, 1]
    )!
}

/// Three rising bars, drawn into `body` (the rounded square, already filled).
///
/// A bar chart rather than a CPU chip or a gauge, because this has to survive being drawn 16
/// points wide in a menu bar strip: three blocks of different heights still say "readings" at that
/// size, where a chip's pins and a gauge's needle are one grey smudge. Everything is a fraction of
/// the body, so a 16 point icon and a 1024 point one are the same drawing rather than one
/// resampled from the other.
///
/// The bars are the app's three headline metrics (CPU, Memory, Disk) in the order the menu bar
/// draws them, in the colours the popover gives them: it is why there are three bars rather than
/// four.
func drawBars(in body: CGRect, size: CGFloat, context: CGContext) {
    // Measured against the body rather than eyeballed: the baseline plus the tallest bar has to
    // leave a margin at the top, or the tallest bar runs off the rounded square and is cut flat by
    // the canvas, which is what the first version of this did.
    let heights: [CGFloat] = [0.26, 0.42, 0.58]
    let barWidth = body.width * 0.155
    let gap = body.width * 0.085
    let totalWidth = barWidth * CGFloat(heights.count) + gap * CGFloat(heights.count - 1)
    let baseline = body.minY + body.height * 0.21
    let corner = barWidth * 0.34
    // The ring is what separates mint and sky from the green; below 0.8 px it vanishes at 16 px.
    let ring = max(body.width * 0.011, 0.8)

    let bars = heights.enumerated().map { index, heightFraction in
        let x = body.midX - totalWidth / 2 + CGFloat(index) * (barWidth + gap)
        let bar = CGRect(
            x: x,
            y: baseline,
            width: barWidth,
            height: body.height * heightFraction
        )
        // Rounded at every corner rather than only at the top: at 16 points a bar is two pixels
        // wide, and a shape with two square corners and two round ones reads as a rendering fault.
        return CGPath(roundedRect: bar, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }

    // Stroked at double width, then filled over: the ring lies outside and bars keep their width.
    context.setStrokeColor(Palette.outline.cgColor)
    context.setLineWidth(ring * 2)
    for bar in bars { context.addPath(bar) }
    context.strokePath()

    for (bar, color) in zip(bars, Palette.bars) {
        context.setFillColor(color.cgColor)
        context.addPath(bar)
        context.fillPath()
    }
}

// MARK: - Rendering

/// One icon, at one pixel size, drawn rather than scaled.
///
/// Rendering each size from the same proportions beats rendering 1024 and resampling: a resampled
/// 16 point icon is a soft grey square, and 16 is the size the menu bar and a settings list draw.
func renderIcon(size: CGFloat) -> Data {
    let pixels = Int(size)
    guard let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("could not create a \(pixels)x\(pixels) context")
    }

    let canvas = CGRect(x: 0, y: 0, width: size, height: size)
    let body = canvas.insetBy(
        dx: size * (1 - Grid.bodyFraction) / 2,
        dy: size * (1 - Grid.bodyFraction) / 2
    )
    let corner = body.width * Grid.cornerFraction

    // The rounded square, clipped so the gradient stops at its edge.
    context.saveGState()
    context.addPath(CGPath(roundedRect: body, cornerWidth: corner, cornerHeight: corner, transform: nil))
    context.clip()
    context.drawLinearGradient(
        makeGradient(),
        start: CGPoint(x: body.midX, y: body.maxY),
        end: CGPoint(x: body.midX, y: body.minY),
        options: []
    )
    context.restoreGState()

    drawBars(in: body, size: size, context: context)

    guard let image = context.makeImage() else { fatalError("could not render \(pixels)x\(pixels)") }
    let representation = NSBitmapImageRep(cgImage: image)
    representation.size = NSSize(width: pixels, height: pixels)
    guard let data = representation.representation(using: .png, properties: [:]) else {
        fatalError("could not encode \(pixels)x\(pixels) as PNG")
    }
    return data
}

// MARK: - The asset catalog

/// One entry per image the catalog asks for: the point size, the scale, and the pixels that means.
let entries: [(points: Int, scale: Int)] = [
    (16, 1), (16, 2),
    (32, 1), (32, 2),
    (128, 1), (128, 2),
    (256, 1), (256, 2),
    (512, 1), (512, 2),
]

let scriptDirectory = URL(fileURLWithPath: CommandLine.arguments[0])
    .deletingLastPathComponent()
let iconset = scriptDirectory
    .deletingLastPathComponent()
    .appendingPathComponent("MacStats/Assets.xcassets/AppIcon.appiconset")

guard FileManager.default.fileExists(atPath: iconset.path) else {
    FileHandle.standardError.write(Data("no AppIcon.appiconset at \(iconset.path)\n".utf8))
    exit(1)
}

var images: [[String: String]] = []
for entry in entries {
    let pixels = entry.points * entry.scale
    let name = "icon_\(entry.points)x\(entry.points)\(entry.scale == 2 ? "@2x" : "").png"
    try renderIcon(size: CGFloat(pixels)).write(to: iconset.appendingPathComponent(name))
    images.append([
        "idiom": "mac",
        "size": "\(entry.points)x\(entry.points)",
        "scale": "\(entry.scale)x",
        "filename": name,
    ])
    print("wrote \(name) (\(pixels)x\(pixels))")
}

// Written rather than edited by hand, so the filenames and the entries cannot drift apart. The key
// order matches what Xcode writes, so opening the catalog in Xcode leaves no diff behind.
let contents: [String: Any] = [
    "images": images.map { image in
        ["filename": image["filename"]!, "idiom": image["idiom"]!, "scale": image["scale"]!, "size": image["size"]!]
    },
    "info": ["author": "xcode", "version": 1],
]
let json = try JSONSerialization.data(
    withJSONObject: contents,
    options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
)
try (String(data: json, encoding: .utf8)! + "\n").write(
    to: iconset.appendingPathComponent("Contents.json"),
    atomically: true,
    encoding: .utf8
)
print("wrote Contents.json")
