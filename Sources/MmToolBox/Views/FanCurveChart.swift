import SwiftUI

/// The active mode drawn as on a drafting sheet: smoothed CPU average → fan speed, exactly the curve the
/// controller follows. The slope is inked in the accent color and the climb to full speed (from the mode's
/// setpoint) in red pencil, with a dimension line spanning it. macOS Auto, as measured, is a dashed
/// reference behind it. The node is where the fan really is, called out with a leader line; when the case
/// or interior adds speed, a short tick from the curve up to `curve + lift` shows how much.
struct FanCurveChart: View {
    let theme: MmTheme
    let mode: FanControlMode
    /// Manual mode's level, 0...1.
    let manualRatio: Double
    /// Current smoothed CPU °C and fan ratio, if known.
    let current: (celsius: Double, ratio: Double)?
    /// Extra speed the curve mode adds for the case and interior (0 = none).
    var lift: Double = 0
    let strings: Strings
    var height: CGFloat = 86

    static let minCelsius = 40.0
    static let maxCelsius = 105.0
    private static let step = 1.0

    var body: some View {
        Canvas { context, size in
            let top: CGFloat = 8, bottom: CGFloat = 26
            let plot = CGRect(x: 6, y: top, width: size.width - 6 - 10, height: size.height - top - bottom)
            func x(_ celsius: Double) -> CGFloat {
                let clamped = min(max(celsius, Self.minCelsius), Self.maxCelsius)
                return plot.minX + CGFloat((clamped - Self.minCelsius) / (Self.maxCelsius - Self.minCelsius)) * plot.width
            }
            func y(_ ratio: Double) -> CGFloat { plot.maxY - CGFloat(min(max(ratio, 0), 1)) * plot.height }
            func samples(_ curve: LinearCurve) -> [CGPoint] {
                stride(from: Self.minCelsius, through: Self.maxCelsius + 0.001, by: Self.step).map {
                    CGPoint(x: x($0), y: y(curve($0)))
                }
            }
            func label(_ text: String, size: CGFloat = 10.5, color: Color? = nil) -> Text {
                Text(text).font(MmFont.hand(size)).foregroundColor(color ?? theme.soft)
            }
            let profile = FanModeProfile.forMode(mode)
            let pencil = StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round)
            let fine = StrokeStyle(lineWidth: 0.6, lineCap: .round, dash: [2, 2])

            // Axes, with arrowheads, as on a sketch of a graph.
            let origin = CGPoint(x: plot.minX, y: plot.maxY)
            let xEnd = CGPoint(x: plot.maxX + 7, y: plot.maxY)
            let yEnd = CGPoint(x: plot.minX, y: plot.minY - 5)
            context.stroke(Sketch.line(from: origin, to: xEnd, seed: Sketch.seed("curve.x")), with: .color(theme.ink.opacity(0.75)), style: pencil)
            context.stroke(Sketch.arrowhead(at: xEnd, from: origin), with: .color(theme.ink.opacity(0.75)), style: pencil)
            context.stroke(Sketch.line(from: CGPoint(x: plot.minX, y: plot.maxY + 2), to: yEnd, seed: Sketch.seed("curve.y")),
                           with: .color(theme.ink.opacity(0.75)), style: pencil)
            context.stroke(Sketch.arrowhead(at: yEnd, from: origin), with: .color(theme.ink.opacity(0.75)), style: pencil)

            let labelY = size.height
            context.draw(label("\(Int(Self.minCelsius))°"), at: CGPoint(x: plot.minX, y: labelY), anchor: .bottomLeading)

            if let profile {
                // Dimension line over the climb: from the setpoint to where the curve reaches full speed.
                let full = profile.curve.points.first(where: { $0.y >= 0.999 })?.x ?? Self.maxCelsius
                let x0 = x(profile.setpoint), x1 = x(full)
                let dimY = plot.maxY + 8
                for (celsius, xx) in [(profile.setpoint, x0), (full, x1)] {
                    var ext = Path()
                    ext.move(to: CGPoint(x: xx, y: y(profile.curve(celsius)) + 4))
                    ext.addLine(to: CGPoint(x: xx, y: dimY + 3))
                    context.stroke(ext, with: .color(theme.soft.opacity(0.7)), style: fine)
                }
                context.stroke(Sketch.line(from: CGPoint(x: x0, y: dimY), to: CGPoint(x: x1, y: dimY),
                                           seed: Sketch.seed("curve.dim"), wobble: 0.5),
                               with: .color(theme.terracotta), style: pencil)
                context.stroke(Sketch.arrowhead(at: CGPoint(x: x0, y: dimY), from: CGPoint(x: x1, y: dimY), size: 3.5),
                               with: .color(theme.terracotta), style: pencil)
                context.stroke(Sketch.arrowhead(at: CGPoint(x: x1, y: dimY), from: CGPoint(x: x0, y: dimY), size: 3.5),
                               with: .color(theme.terracotta), style: pencil)
                context.draw(label("\(Int(profile.setpoint))°"), at: CGPoint(x: x0, y: labelY), anchor: .bottom)
                context.draw(label("\(Int(full))°"), at: CGPoint(x: x1, y: labelY), anchor: .bottom)
                context.draw(label(strings.curveClimb, size: 10, color: theme.terracotta),
                             at: CGPoint(x: (x0 + x1) / 2, y: labelY), anchor: .bottom)
            } else {
                context.draw(label("\(Int(Self.maxCelsius))°"), at: CGPoint(x: plot.maxX, y: labelY), anchor: .bottomTrailing)
            }

            // macOS Auto (measured): the main line in Auto, a faint dashed reference behind a curve mode.
            if mode != .manual {
                let isMain = mode == .auto
                let points = samples(FanModeProfile.autoReference)
                if isMain {
                    Self.ink(context, points, seed: Sketch.seed("curve.auto"), color: theme.ink.opacity(0.85))
                } else {
                    context.stroke(Self.smoothPath(points), with: .color(theme.soft.opacity(0.75)),
                                   style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round, dash: [3, 3]))
                    context.draw(label(strings.curveMacOS, size: 10),
                                 at: CGPoint(x: x(100) + 4, y: y(0.45)), anchor: .leading)
                }
            }

            if let profile {
                let points = samples(profile.curve)
                let split = Int(((profile.setpoint - Self.minCelsius) / Self.step).rounded())
                Self.ink(context, points, seed: Sketch.seed("curve." + mode.rawValue), color: theme.accent, to: split)
                Self.ink(context, points, seed: Sketch.seed("curve." + mode.rawValue), color: theme.terracotta, from: split)

                // The case / interior lift at the current temperature.
                if let now = current, lift >= 0.02 {
                    let base = profile.curve(now.celsius)
                    var bar = Path()
                    bar.move(to: CGPoint(x: x(now.celsius), y: y(base)))
                    bar.addLine(to: CGPoint(x: x(now.celsius), y: y(base + lift)))
                    context.stroke(bar, with: .color(theme.accent.opacity(0.7)),
                                   style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    context.draw(label(strings.curveLift(Int((lift * 100).rounded())), size: 10),
                                 at: CGPoint(x: x(now.celsius) + 7, y: y(base + lift)), anchor: .leading)
                }
            } else if mode == .manual {
                let points = [CGPoint(x: plot.minX, y: y(manualRatio)), CGPoint(x: plot.maxX, y: y(manualRatio))]
                context.stroke(Sketch.line(from: points[0], to: points[1], seed: Sketch.seed("curve.manual")),
                               with: .color(theme.accent), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                context.stroke(Sketch.line(from: points[0], to: points[1], seed: Sketch.seed("curve.manual2"), wobble: 1.5),
                               with: .color(theme.accent.opacity(0.4)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            }

            // Where the fan really is: a drafting node, called out with a leader line.
            guard let now = current else { return }
            let center = CGPoint(x: x(now.celsius), y: y(now.ratio))
            context.fill(Path(ellipseIn: CGRect(x: center.x - 2.6, y: center.y - 2.6, width: 5.2, height: 5.2)),
                         with: .color(theme.accent))
            context.stroke(Path(ellipseIn: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)),
                           with: .color(theme.accent), lineWidth: 0.8)
            let goLeft = center.x > plot.maxX - 70
            let goDown = center.y - 18 < plot.minY
            let dx: CGFloat = goLeft ? -1 : 1, dy: CGFloat = goDown ? 1 : -1
            let elbow = CGPoint(x: center.x + dx * 15, y: center.y + dy * 15)
            let end = CGPoint(x: elbow.x + dx * 8, y: elbow.y)
            var leader = Path()
            leader.move(to: CGPoint(x: center.x + dx * 5, y: center.y + dy * 5))
            leader.addLine(to: elbow)
            leader.addLine(to: end)
            context.stroke(leader, with: .color(theme.soft), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            context.draw(label("\(strings.now) \(Int(now.celsius.rounded()))°", size: 11, color: theme.ink),
                         at: CGPoint(x: end.x + dx * 2, y: end.y), anchor: goLeft ? .trailing : .leading)
        }
        .frame(height: height)
    }

    /// A curve inked twice: a firm stroke with a slight tremor, then a lighter pass slightly off it.
    private static func ink(_ context: GraphicsContext, _ points: [CGPoint], seed: UInt64, color: Color,
                            from: Int? = nil, to: Int? = nil) {
        let a = from ?? 0, b = to ?? points.count - 1
        let firm = Sketch.tremble(points, seed: seed, amp: 0.5)
        let light = Sketch.tremble(points, seed: seed &+ 11, amp: 1.0, every: 5)
        context.stroke(smoothPath(firm, from: a, to: b), with: .color(color),
                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        context.stroke(smoothPath(light, from: a, to: b), with: .color(color.opacity(0.4)),
                       style: StrokeStyle(lineWidth: 0.7, lineCap: .round, lineJoin: .round))
    }

    private static func smoothPath(_ points: [CGPoint]) -> Path {
        smoothPath(points, from: 0, to: points.count - 1)
    }

    /// Catmull-Rom through `points[from...to]` as cubic Béziers, using the neighbours outside the range
    /// for tangents so two adjacent spans meet without a kink.
    private static func smoothPath(_ points: [CGPoint], from: Int, to: Int) -> Path {
        var path = Path()
        guard to > from, points.indices.contains(from), points.indices.contains(to) else { return path }
        path.move(to: points[from])
        for i in from..<to {
            let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
            // Control points kept within the span's own height, so the curve never overshoots at a kink
            // (where the climb starts) and stays true to the piecewise-linear curve it draws.
            let lo = min(p1.y, p2.y), hi = max(p1.y, p2.y)
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: min(max(p1.y + (p2.y - p0.y) / 6, lo), hi))
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: min(max(p2.y - (p3.y - p1.y) / 6, lo), hi))
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }
}
