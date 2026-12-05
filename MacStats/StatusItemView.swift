import Cocoa

/// The menu bar item, drawn directly: one slot per metric, sized for its widest value, so nothing jitters.
final class StatusItemView: NSView {
    struct Metric {
        enum ValueStyle {
            case percentage
            case temperature(TemperatureUnit)
            case text(String)
        }

        let kind: MetricKind
        let value: Double?
        let valueStyle: ValueStyle
        var level: MetricLevel = .normal
        /// The micro-bar's fill, 0...1; nil draws no bar.
        var fraction: Double?
        var symbolName: String
        /// Read by VoiceOver in place of the drawn value when set.
        var spokenValue: String?

        init(kind: MetricKind, percentage: Double?, level: MetricLevel = .normal) {
            self.kind = kind
            self.value = percentage
            self.valueStyle = .percentage
            self.level = level
            self.fraction = percentage.flatMap { $0.isFinite ? min(max($0 / 100, 0), 1) : nil }
            self.symbolName = kind.symbolName
        }

        init(kind: MetricKind, celsius: Double?, unit: TemperatureUnit, level: MetricLevel = .normal) {
            self.kind = kind
            self.value = celsius.map(unit.value(fromCelsius:))
            self.valueStyle = .temperature(unit)
            self.level = level
            self.fraction = celsius.flatMap { $0.isFinite ? min(max($0 / 100, 0), 1) : nil }
            self.symbolName = kind.symbolName
            self.spokenValue = celsius.map(unit.formatted(celsius:))
        }

        init(kind: MetricKind, text: String, spokenValue: String? = nil, level: MetricLevel = .normal) {
            self.kind = kind
            self.value = nil
            self.valueStyle = .text(text)
            self.level = level
            self.symbolName = kind.symbolName
            self.spokenValue = spokenValue
        }

        init(kind: MetricKind, stats: SystemStats, unit: TemperatureUnit) {
            let level = stats.level(of: kind)
            switch kind {
            case .cpu: self.init(kind: kind, percentage: stats.cpuUsage, level: level)
            case .memory: self.init(kind: kind, percentage: stats.memoryUsage.percentage, level: level)
            case .disk: self.init(kind: kind, percentage: stats.diskUsage.percentage, level: level)
            case .temperature: self.init(kind: kind, celsius: stats.temperature?.celsius, unit: unit, level: level)
            case .battery: self.init(kind: kind, percentage: stats.battery?.percentage, level: level)
            case .thermalPressure:
                self.init(kind: kind, text: stats.thermalPressure.shortValue, spokenValue: stats.thermalPressure.rawValue, level: level)
            case .memoryPressure:
                self.init(kind: kind, text: stats.memoryPressure.shortValue, spokenValue: stats.memoryPressure.rawValue, level: level)
            case .uptime:
                self.init(kind: kind, text: stats.uptime.shortValue, spokenValue: stats.uptime.formatted, level: level)
            }
            symbolName = stats.symbolName(for: kind)
        }

        /// Unpadded: the view right-aligns values, and monospaced digits keep them from shifting.
        var formattedValue: String {
            switch valueStyle {
            case .percentage:
                guard let value, value.isFinite else { return "--%" }
                return "\(Int(max(0, min(100, value)).rounded()))%"
            case .temperature:
                guard let value, value.isFinite, abs(value) < 10_000 else { return "--°" }
                return "\(Int(value.rounded()))°"
            case .text(let text):
                return text
            }
        }

        var accessibilityDescription: String {
            let value = formattedValue.hasPrefix("--") ? "unavailable" : (spokenValue ?? formattedValue)
            return "\(kind.title) \(value)"
        }
    }

    // MARK: - Geometry

    static func width(for format: DisplayFormat, kinds: [MetricKind], showsDevDot: Bool = BuildInfo.isDevBuild) -> CGFloat {
        let kinds = kinds.isEmpty ? [.cpu] : kinds
        let slots = kinds.reduce(0) { $0 + slotWidth(for: $1, format: format) }
        return slots + CGFloat(kinds.count - 1) * slotGap(for: format) + 2 * inset + (showsDevDot ? devDotSpace : 0)
    }

    /// The icon (compact) or label (vertical) plus the value box, without the gap to the next slot.
    static func slotWidth(for kind: MetricKind, format: DisplayFormat) -> CGFloat {
        switch format {
        case .compact: return iconSize + iconGap + valueWidth(for: kind, format: format)
        case .vertical: return max(valueWidth(for: kind, format: format), ceil(labelWidth(kind.shortLabel)))
        }
    }

    /// The box the value is right-aligned in: room for the widest value the metric can show.
    static func valueWidth(for kind: MetricKind, format: DisplayFormat) -> CGFloat {
        format == .compact ? compactValueWidths[kind] ?? 0 : verticalValueWidths[kind] ?? 0
    }

    static func valueFont(for format: DisplayFormat) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: format == .compact ? 12 : 11, weight: .medium)
    }

    /// Sizes each slot: three digits cover any °F reading, and "100d" an uptime past three months.
    static func widestValues(for kind: MetricKind) -> [String] {
        switch kind {
        case .cpu, .memory, .disk, .battery: return ["100%", "--%"]
        case .temperature: return ["212°", "--°"]
        case .thermalPressure: return [ThermalPressureLevel.nominal, .fair, .serious, .critical, .unknown].map(\.shortValue)
        case .memoryPressure: return [MemoryPressureLevel.normal, .warning, .critical].map(\.shortValue)
        case .uptime: return ["100d", "23h", "59m"]
        }
    }

    private static let compactValueWidths = measuredValueWidths(.compact)
    private static let verticalValueWidths = measuredValueWidths(.vertical)

    private static func measuredValueWidths(_ format: DisplayFormat) -> [MetricKind: CGFloat] {
        let attributes: [NSAttributedString.Key: Any] = [.font: valueFont(for: format)]
        return Dictionary(uniqueKeysWithValues: MetricKind.allCases.map { kind in
            (kind, ceil(widestValues(for: kind).map { ($0 as NSString).size(withAttributes: attributes).width }.max() ?? 0))
        })
    }

    private static func labelWidth(_ label: String) -> CGFloat {
        (label as NSString).size(withAttributes: [.font: labelFont]).width
    }

    private static func slotGap(for format: DisplayFormat) -> CGFloat {
        format == .compact ? 9 : 6
    }

    private static let inset: CGFloat = 3
    private static let iconSize: CGFloat = 14
    private static let iconGap: CGFloat = 3
    private static let devDotSpace: CGFloat = 6
    private static let devDotSize: CGFloat = 4
    private static let labelFont = NSFont.systemFont(ofSize: 9, weight: .medium)
    private static let barHeight: CGFloat = 2

    // MARK: - State

    private struct Line: Equatable {
        let kind: MetricKind
        let text: String
        /// Empty in the vertical format, which draws no icon.
        let symbolName: String
        /// `.normal` unless high values are highlighted, so the setting being off never causes a redraw.
        let level: MetricLevel
        /// Whole percent, and nil unless micro-bars are shown, so a bar only redraws when it visibly moves.
        let bar: Int?
    }

    /// `secondary` is a right click or Control-click, which opens the menu instead of the popover.
    var onClick: ((_ secondary: Bool) -> Void)?
    private(set) var format: DisplayFormat = .vertical
    private var lines: [Line] = []
    private var spokenMetrics: [String] = []
    private var iconCache: [String: NSImage] = [:]

    var showsDevDot = BuildInfo.isDevBuild {
        didSet { if showsDevDot != oldValue { needsDisplay = true } }
    }

    var preferredWidth: CGFloat {
        Self.width(for: format, kinds: lines.map(\.kind), showsDevDot: showsDevDot)
    }

    /// Marks the view for redraw only when what it draws changed; returns whether it did.
    @discardableResult
    func update(metrics: [Metric], format: DisplayFormat, highlightsHighValues: Bool = true, showsMicroBars: Bool = false) -> Bool {
        spokenMetrics = metrics.map(\.accessibilityDescription)
        let lines = metrics.map { metric in
            Line(
                kind: metric.kind,
                text: metric.formattedValue,
                symbolName: format == .compact ? metric.symbolName : "",
                level: highlightsHighValues ? metric.level : .normal,
                bar: showsMicroBars ? metric.fraction.map { Int(($0 * 100).rounded()) } : nil
            )
        }
        guard lines != self.lines || format != self.format else { return false }
        self.lines = lines
        self.format = format
        needsDisplay = true
        return true
    }

    // MARK: - Events and accessibility

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) { onClick?(event.modifierFlags.contains(.control)) }
    override func rightMouseUp(with event: NSEvent) { onClick?(true) }

    /// A button in the menu bar; without a click handler (the Settings preview) a read-only image.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { onClick == nil ? .image : .button }
    override func accessibilityLabel() -> String? { (["MacStats"] + spokenMetrics).joined(separator: ", ") }
    override func accessibilityPerformPress() -> Bool {
        guard let onClick else { return false }
        onClick(false)
        return true
    }
    override func accessibilityPerformShowMenu() -> Bool {
        guard let onClick else { return false }
        onClick(true)
        return true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let font = Self.valueFont(for: format)
        let hasBars = lines.contains { $0.bar != nil }

        // Laid out on cap heights rather than line heights, so the stack is optically centred.
        let valueCap = font.capHeight
        let labelCap = Self.labelFont.capHeight
        let barSpace = hasBars ? Self.barHeight + 1.5 : 0
        let labelSpace = format == .vertical ? labelCap + (hasBars ? 2 : 3) : 0
        let stack = barSpace + valueCap + labelSpace
        let bottom = ((bounds.height - stack) / 2).rounded()
        let valueBaseline = bottom + barSpace

        var slotX = Self.inset
        for line in lines {
            let slotRight = slotX + Self.slotWidth(for: line.kind, format: format)
            let valueWidth = Self.valueWidth(for: line.kind, format: format)
            let tint = line.level.color.map { NSColor(resource: $0) } ?? .labelColor

            if let bar = line.bar {
                let rect = CGRect(x: slotRight - valueWidth, y: bottom, width: valueWidth, height: Self.barHeight)
                drawBar(fraction: CGFloat(bar) / 100, in: rect, tint: tint)
            }
            drawText(line.text, font: font, color: tint, rightEdge: slotRight, baseline: valueBaseline)

            switch format {
            case .vertical:
                drawText(line.kind.shortLabel, font: Self.labelFont, color: .labelColor, rightEdge: slotRight, baseline: valueBaseline + valueCap + labelSpace - labelCap)
            case .compact:
                if let icon = icon(named: line.symbolName, title: line.kind.title) {
                    let size = Self.iconSize
                    drawTemplate(icon, aspectFitIn: CGRect(x: slotX, y: valueBaseline + valueCap / 2 - size / 2, width: size, height: size))
                }
            }
            slotX = slotRight + Self.slotGap(for: format)
        }

        if showsDevDot {
            let size = Self.devDotSize
            let x = slotX - Self.slotGap(for: format) + Self.devDotSpace - size
            NSColor.systemOrange.setFill()
            NSBezierPath(ovalIn: CGRect(x: x, y: (bounds.height - size) / 2, width: size, height: size)).fill()
        }
    }

    private func drawText(_ text: String, font: NSFont, color: NSColor, rightEdge: CGFloat, baseline: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let string = text as NSString
        let width = string.size(withAttributes: attributes).width
        // Without `.usesLineFragmentOrigin` the rect's origin is the baseline.
        string.draw(with: CGRect(x: rightEdge - width, y: baseline, width: width, height: 0), options: [], attributes: attributes)
    }

    private func drawBar(fraction: CGFloat, in rect: CGRect, tint: NSColor) {
        let radius = rect.height / 2
        NSColor.labelColor.withAlphaComponent(0.2).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        guard fraction > 0 else { return }
        var fill = rect
        fill.size.width = max(rect.height, rect.width * min(fraction, 1))
        tint.setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
    }

    /// Symbols differ in aspect ratio, so each is scaled to fit the box rather than stretched to fill it.
    private func drawTemplate(_ image: NSImage, aspectFitIn box: CGRect) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let rect = backingAlignedRect(
            CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height),
            options: .alignAllEdgesNearest
        )

        // A template image drawn into a custom view is not tinted for us. Recolouring the glyph inside its
        // own layer works in both appearances; masking a filled rect left solid squares in Dark Aqua.
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        image.draw(in: rect)
        NSColor.labelColor.setFill()
        rect.fill(using: .sourceAtop)
        context.endTransparencyLayer()
    }

    private func icon(named symbolName: String, title: String) -> NSImage? {
        if let cached = iconCache[symbolName] { return cached }
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) else { return nil }
        let image = symbol.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)) ?? symbol
        iconCache[symbolName] = image
        return image
    }
}
