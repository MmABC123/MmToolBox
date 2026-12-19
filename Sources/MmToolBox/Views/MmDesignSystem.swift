import SwiftUI
import AppKit

// MARK: - Color tokens (drafting sheet)

/// Light is pencil on drafting paper; dark is a cyanotype blueprint (white lines on blue).
public struct MmTheme: Sendable {
    public let isDark: Bool

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    fileprivate static func hex(_ value: UInt32, _ alpha: Double = 1) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    /// The sheet itself.
    public var bg: Color { Self.hex(isDark ? 0x1C4A80 : 0xF5F1E6) }
    /// A panel laid on the sheet (process list, menu bar preview).
    public var surface: Color { isDark ? Color.white.opacity(0.06) : Self.hex(0xFBF9F3) }
    public var surfaceMuted: Color { isDark ? Color.white.opacity(0.04) : Self.hex(0x27303B, 0.04) }
    /// Pencil or chalk lines that frame things.
    public var border: Color { isDark ? Self.hex(0xE6F0FF, 0.55) : Self.hex(0x27303B, 0.55) }
    public var ink: Color { Self.hex(isDark ? 0xF0F6FF : 0x27303B) }
    public var soft: Color { isDark ? Self.hex(0xDCEAFF, 0.68) : Self.hex(0x27303B, 0.62) }
    /// Blue pencil on paper, pale cyan chalk on the blueprint.
    public var accent: Color { Self.hex(isDark ? 0xA9DCFF : 0x1F5FA8) }
    /// Red pencil: the climb to full speed, overheating, revisions.
    public var terracotta: Color { Self.hex(isDark ? 0xFF9C7E : 0xC4432A) }
    public var amber: Color { Self.hex(isDark ? 0xFFD27A : 0xB7791F) }
    /// Fill behind a selected control.
    public var selectionFill: Color { isDark ? Color.white.opacity(0.10) : Self.hex(0x1F5FA8, 0.08) }
    public var gridMinor: Color { isDark ? Color.white.opacity(0.06) : Self.hex(0x4682BE, 0.12) }
    public var gridMajor: Color { isDark ? Color.white.opacity(0.15) : Self.hex(0x4682BE, 0.26) }

    /// The sheet color for AppKit chrome around SwiftUI (the popover's arrow).
    public static func sheetNSColor(isDark: Bool) -> NSColor {
        isDark ? NSColor(srgbRed: 0x1C / 255, green: 0x4A / 255, blue: 0x80 / 255, alpha: 1)
               : NSColor(srgbRed: 0xF5 / 255, green: 0xF1 / 255, blue: 0xE6 / 255, alpha: 1)
    }
}

// MARK: - Type

/// Three voices, as on a drawing: technical lettering for labels and figures, handwriting for notes.
public enum MmFont {
    /// Small caps-style labels (CPU, PRESSURE, NETWORK): monospaced, set with tracking by the caller.
    public static func lettering(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .monospaced)
    }

    /// Live numbers that must not jump around as they change: rpm, rates, percentages in lists.
    public static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// The big readouts: DIN, the lettering of engineering drawings, with tabular figures.
    public static func figure(_ size: CGFloat) -> Font {
        if let font = NSFont(name: "DINAlternate-Bold", size: size) {
            return Font(font).monospacedDigit()
        }
        return .system(size: size, weight: .semibold, design: .monospaced)
    }

    /// Notes, headings and buttons: Noteworthy, falling back to a Chinese handwriting face where installed.
    public static func hand(_ size: CGFloat, bold: Bool = false) -> Font {
        Font(handNSFont(size, bold: bold))
    }

    private static let cjkHandNames = ["HanziPenSC-W3", "HannotateSC-W5"]
    private static let cjkHandBoldNames = ["HanziPenSC-W5", "HannotateSC-W7", "HanziPenSC-W3"]

    static func handNSFont(_ size: CGFloat, bold: Bool) -> NSFont {
        let base = NSFont(name: bold ? "Noteworthy-Bold" : "Noteworthy-Light", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        let cascade = (bold ? cjkHandBoldNames : cjkHandNames)
            .filter { NSFont(name: $0, size: size) != nil }
            .map { NSFontDescriptor(fontAttributes: [.name: $0]) }
        guard !cascade.isEmpty else { return base }
        let descriptor = base.fontDescriptor.addingAttributes([.cascadeList: cascade])
        return NSFont(descriptor: descriptor, size: size) ?? base
    }
}

// MARK: - Sketched geometry

/// Hand-drawn lines that look the same every time they're drawn: all wobble comes from a fixed seed,
/// so nothing shivers when the readings refresh.
public enum Sketch {
    /// A stable seed from a name (FNV-1a; `hashValue` changes between launches).
    public static func seed(_ name: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in name.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }

    /// Deterministic value in -1...1 for (seed, index).
    public static func noise(_ seed: UInt64, _ index: Int) -> CGFloat {
        var z = seed &+ UInt64(bitPattern: Int64(index)) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return CGFloat(Double(z >> 11) / Double(1 << 53)) * 2 - 1
    }

    /// One pencil stroke from `a` to `b`: ends nudged a little, the middle bowed a little.
    public static func line(from a: CGPoint, to b: CGPoint, seed: UInt64, wobble: CGFloat = 1) -> Path {
        var path = Path()
        addLine(to: &path, from: a, to: b, seed: seed, wobble: wobble)
        return path
    }

    static func addLine(to path: inout Path, from a: CGPoint, to b: CGPoint, seed: UInt64, wobble: CGFloat) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(hypot(dx, dy), 0.001)
        let nx = -dy / length, ny = dx / length
        let end: CGFloat = 0.7 * wobble
        let start = CGPoint(x: a.x + noise(seed, 0) * end, y: a.y + noise(seed, 1) * end)
        let finish = CGPoint(x: b.x + noise(seed, 2) * end, y: b.y + noise(seed, 3) * end)
        path.move(to: start)
        // Long lines get two bows, like a hand that re-steadies halfway.
        let bow = min(length * 0.016, 1.8) * wobble
        if length > 120 {
            let mid = CGPoint(x: (start.x + finish.x) / 2 + nx * noise(seed, 4) * bow * 0.6,
                              y: (start.y + finish.y) / 2 + ny * noise(seed, 4) * bow * 0.6)
            for (i, (p, q)) in [(start, mid), (mid, finish)].enumerated() {
                let b2 = noise(seed, 5 + i) * bow
                path.addQuadCurve(to: q, control: CGPoint(x: (p.x + q.x) / 2 + nx * b2, y: (p.y + q.y) / 2 + ny * b2))
            }
        } else {
            let b1 = noise(seed, 5) * bow
            path.addQuadCurve(to: finish, control: CGPoint(x: (start.x + finish.x) / 2 + nx * b1,
                                                           y: (start.y + finish.y) / 2 + ny * b1))
        }
    }

    /// A box drawn as four strokes that overshoot the corners slightly.
    public static func rect(_ r: CGRect, seed: UInt64, wobble: CGFloat = 1, overshoot: CGFloat = 1.6) -> Path {
        var path = Path()
        let o = overshoot
        let corners: [(CGPoint, CGPoint)] = [
            (CGPoint(x: r.minX - o, y: r.minY), CGPoint(x: r.maxX + o * 0.4, y: r.minY)),
            (CGPoint(x: r.maxX, y: r.minY - o * 0.4), CGPoint(x: r.maxX, y: r.maxY + o)),
            (CGPoint(x: r.maxX + o, y: r.maxY), CGPoint(x: r.minX - o * 0.4, y: r.maxY)),
            (CGPoint(x: r.minX, y: r.maxY + o * 0.4), CGPoint(x: r.minX, y: r.minY - o))
        ]
        for (i, side) in corners.enumerated() {
            addLine(to: &path, from: side.0, to: side.1, seed: seed &+ UInt64(i * 31), wobble: wobble)
        }
        return path
    }

    /// The loop a hand draws to circle something: a little more than one turn, not quite closed.
    public static func ellipse(in r: CGRect, seed: UInt64) -> Path {
        var path = Path()
        let steps = 40
        let start = -CGFloat.pi * 0.9 + noise(seed, 0) * 0.3
        let sweep = CGFloat.pi * 2.18
        let tilt = noise(seed, 1) * 0.05
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let angle = start + sweep * t
            // Radius drifts outward over the turn so the ends pass each other.
            let drift = 1 + (t - 0.5) * 0.10
            let x0 = cos(angle) * r.width / 2 * drift
            let y0 = sin(angle) * r.height / 2 * drift
            let point = CGPoint(x: r.midX + x0 * cos(tilt) - y0 * sin(tilt),
                                y: r.midY + x0 * sin(tilt) + y0 * cos(tilt))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    /// The same polyline with a slow, small tremor across it (amp in points).
    public static func tremble(_ points: [CGPoint], seed: UInt64, amp: CGFloat = 0.6, every: Int = 7) -> [CGPoint] {
        guard points.count > 1 else { return points }
        return points.enumerated().map { i, p in
            let k = i / every, f = CGFloat(i % every) / CGFloat(every)
            let a = noise(seed, k), b = noise(seed, k + 1)
            let smooth = f * f * (3 - 2 * f)
            return CGPoint(x: p.x, y: p.y + (a + (b - a) * smooth) * amp)
        }
    }

    /// An open arrowhead at `tip`, pointing away from `from`.
    public static func arrowhead(at tip: CGPoint, from: CGPoint, size: CGFloat = 4.5) -> Path {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        var path = Path()
        path.move(to: CGPoint(x: tip.x - size * cos(angle - 0.45), y: tip.y - size * sin(angle - 0.45)))
        path.addLine(to: tip)
        path.addLine(to: CGPoint(x: tip.x - size * cos(angle + 0.45), y: tip.y - size * sin(angle + 0.45)))
        return path
    }

    /// Parallel 45° hatch lines filling `rect` (clip to the shape you want hatched).
    public static func hatch(_ rect: CGRect, spacing: CGFloat = 3.5, reversed: Bool = false) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            if reversed {
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x + rect.height, y: rect.maxY))
            } else {
                path.move(to: CGPoint(x: x, y: rect.maxY))
                path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            }
            x += spacing
        }
        return path
    }
}

struct SketchRectShape: Shape {
    var seed: UInt64
    var wobble: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        Sketch.rect(rect.insetBy(dx: 0.5, dy: 0.5), seed: seed, wobble: wobble)
    }
}

struct SketchEllipseShape: Shape {
    var seed: UInt64

    func path(in rect: CGRect) -> Path {
        Sketch.ellipse(in: rect, seed: seed)
    }
}

/// A horizontal pencil line across the middle of its frame.
struct SketchLineShape: Shape {
    var seed: UInt64

    func path(in rect: CGRect) -> Path {
        Sketch.line(from: CGPoint(x: rect.minX, y: rect.midY), to: CGPoint(x: rect.maxX, y: rect.midY), seed: seed)
    }
}

extension View {
    /// A box drawn twice in pencil, the second pass lighter, the way a draftsman goes over a line.
    func sketchBorder(_ color: Color, seed: UInt64, lineWidth: CGFloat = 1, dashed: Bool = false,
                      fill: Color? = nil) -> some View {
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: dashed ? [3, 2.5] : [])
        return self
            .background(fill.map { Rectangle().fill($0).padding(1) })
            .overlay(
                ZStack {
                    SketchRectShape(seed: seed).stroke(color, style: style)
                    if !dashed {
                        SketchRectShape(seed: seed &+ 977, wobble: 1.4)
                            .stroke(color.opacity(0.4), style: StrokeStyle(lineWidth: lineWidth * 0.6, lineCap: .round))
                    }
                }
                .allowsHitTesting(false)
            )
    }

    func sketchBorder(_ color: Color, id: String, lineWidth: CGFloat = 1, dashed: Bool = false,
                      fill: Color? = nil) -> some View {
        sketchBorder(color, seed: Sketch.seed(id), lineWidth: lineWidth, dashed: dashed, fill: fill)
    }

    /// The drawing sheet: grid paper behind, a double ruled frame around.
    func draftingSheet(_ theme: MmTheme, frameInset: CGFloat = 6, id: String) -> some View {
        self
            .background(
                ZStack {
                    theme.bg
                    GridPaper(theme: theme)
                }
            )
            .overlay(
                ZStack {
                    SketchRectShape(seed: Sketch.seed(id), wobble: 1.2)
                        .stroke(theme.border, lineWidth: 1.1)
                        .padding(frameInset)
                    SketchRectShape(seed: Sketch.seed(id + ".inner"), wobble: 0.8)
                        .stroke(theme.border.opacity(0.45), lineWidth: 0.5)
                        .padding(frameInset + 3)
                }
                .allowsHitTesting(false)
            )
    }
}

/// Grid paper: an 8 pt grid with heavier lines every 40 pt.
struct GridPaper: View {
    let theme: MmTheme

    var body: some View {
        Canvas { context, size in
            var minor = Path(), major = Path()
            var x: CGFloat = 0, i = 0
            while x <= size.width {
                if i % 5 == 0 { major.move(to: CGPoint(x: x, y: 0)); major.addLine(to: CGPoint(x: x, y: size.height)) }
                else { minor.move(to: CGPoint(x: x, y: 0)); minor.addLine(to: CGPoint(x: x, y: size.height)) }
                x += 8; i += 1
            }
            var y: CGFloat = 0
            i = 0
            while y <= size.height {
                if i % 5 == 0 { major.move(to: CGPoint(x: 0, y: y)); major.addLine(to: CGPoint(x: size.width, y: y)) }
                else { minor.move(to: CGPoint(x: 0, y: y)); minor.addLine(to: CGPoint(x: size.width, y: y)) }
                y += 8; i += 1
            }
            context.stroke(minor, with: .color(theme.gridMinor), lineWidth: 0.5)
            context.stroke(major, with: .color(theme.gridMajor), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Checkbox

public struct MmCheckbox: View {
    public let theme: MmTheme
    public let isChecked: Bool
    /// Some, not all, of what the box stands for is ticked: drawn as a short pencil dash.
    public let isMixed: Bool
    public let action: () -> Void

    public init(theme: MmTheme, isChecked: Bool, isMixed: Bool = false, action: @escaping () -> Void) {
        self.theme = theme
        self.isChecked = isChecked
        self.isMixed = isMixed
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                Color.clear.frame(width: 14, height: 14)
                    .sketchBorder(theme.ink, id: "checkbox", lineWidth: 0.9)
                if isChecked {
                    Canvas { context, _ in
                        var tick = Path()
                        tick.move(to: CGPoint(x: 3, y: 9))
                        tick.addQuadCurve(to: CGPoint(x: 7, y: 14), control: CGPoint(x: 5, y: 11))
                        tick.addQuadCurve(to: CGPoint(x: 17, y: 0), control: CGPoint(x: 10, y: 6))
                        context.stroke(tick, with: .color(theme.accent),
                                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    }
                    .frame(width: 18, height: 16)
                    .offset(x: 2, y: -2)
                } else if isMixed {
                    SketchLineShape(seed: Sketch.seed("checkbox.mixed"))
                        .stroke(theme.accent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        .frame(width: 8, height: 2)
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Slider

/// A ruled track with tick marks; the set part is inked heavier, the thumb is a drafting node.
public struct MmSlider: View {
    public let theme: MmTheme
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public var step: Double
    /// Called with `true` while dragging and `false` once the drag ends.
    public var onEditingChanged: (Bool) -> Void

    public init(
        theme: MmTheme,
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double = 1.0,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.theme = theme
        self._value = value
        self.range = range
        self.step = step
        self.onEditingChanged = onEditingChanged
    }

    private var normalized: Double {
        let span = max(range.upperBound - range.lowerBound, 0.0001)
        return min(max((value - range.lowerBound) / span, 0.0), 1.0)
    }

    public var body: some View {
        GeometryReader { geo in
            let thumbSize: CGFloat = 12
            let trackWidth = max(geo.size.width - thumbSize, 1)
            let thumbX = CGFloat(normalized) * trackWidth

            ZStack(alignment: .leading) {
                Canvas { context, size in
                    let y = size.height / 2
                    let x0 = thumbSize / 2, x1 = size.width - thumbSize / 2
                    let seed = Sketch.seed("slider")
                    context.stroke(Sketch.line(from: CGPoint(x: x0, y: y), to: CGPoint(x: x1, y: y), seed: seed),
                                   with: .color(theme.border), lineWidth: 0.9)
                    var ticks = Path()
                    for i in 0...10 {
                        let x = x0 + (x1 - x0) * CGFloat(i) / 10
                        let h: CGFloat = i % 5 == 0 ? 4 : 2
                        ticks.move(to: CGPoint(x: x, y: y + 2))
                        ticks.addLine(to: CGPoint(x: x, y: y + 2 + h))
                    }
                    context.stroke(ticks, with: .color(theme.soft), lineWidth: 0.6)
                    if thumbX > 1 {
                        context.stroke(Sketch.line(from: CGPoint(x: x0, y: y), to: CGPoint(x: x0 + thumbX, y: y),
                                                   seed: seed &+ 3, wobble: 0.6),
                                       with: .color(theme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                }

                ZStack {
                    Circle().fill(theme.bg)
                    Circle().strokeBorder(theme.accent, lineWidth: 1.4)
                    Circle().fill(theme.accent).frame(width: 3, height: 3)
                }
                .frame(width: thumbSize, height: thumbSize)
                .offset(x: thumbX)
            }
            .frame(height: 20)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let ratio = min(max((gesture.location.x - thumbSize / 2) / trackWidth, 0.0), 1.0)
                        let raw = range.lowerBound + Double(ratio) * (range.upperBound - range.lowerBound)
                        value = min(max((raw / step).rounded() * step, range.lowerBound), range.upperBound)
                        onEditingChanged(true)
                    }
                    .onEnded { _ in onEditingChanged(false) }
            )
        }
        .frame(height: 20)
    }
}

// MARK: - Meter

/// A sketched bar, hatched up to the reading.
public struct MmLinearMeter: View {
    public let theme: MmTheme
    public let ratio: Double
    /// Overrides the default accent / high-value terracotta fill.
    public var tint: Color?
    public var id: String

    public init(theme: MmTheme, ratio: Double, tint: Color? = nil, id: String = "meter") {
        self.theme = theme
        self.ratio = min(max(ratio, 0.0), 1.0)
        self.tint = tint
        self.id = id
    }

    public var body: some View {
        Canvas { context, size in
            let fillColor = tint ?? (ratio >= 0.85 ? theme.terracotta : theme.accent)
            let box = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 0.5)
            let filled = CGRect(x: box.minX, y: box.minY, width: box.width * CGFloat(ratio), height: box.height)
            if filled.width > 0.5 {
                context.drawLayer { layer in
                    layer.clip(to: Path(filled))
                    layer.stroke(Sketch.hatch(box, spacing: 2.6), with: .color(fillColor), lineWidth: 0.9)
                }
                var edge = Path()
                edge.move(to: CGPoint(x: filled.maxX, y: box.minY - 1))
                edge.addLine(to: CGPoint(x: filled.maxX, y: box.maxY + 1))
                context.stroke(edge, with: .color(fillColor), lineWidth: 1.1)
            }
            context.stroke(Sketch.rect(box, seed: Sketch.seed(id), wobble: 0.7, overshoot: 1.2),
                           with: .color(theme.border), lineWidth: 0.8)
        }
        .frame(height: 6)
    }
}
