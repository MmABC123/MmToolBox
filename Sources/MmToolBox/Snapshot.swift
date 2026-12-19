import AppKit
import SwiftUI

/// Developer tool behind `MmToolBox --snapshot <dir> [secondsOfHistory]`: renders the popover and the main
/// window to PNG (English/Chinese × light/dark, 2×) from live readings, and the four mode curves to SVG,
/// for the README. Runs with `AppState.isSnapshotMode`, so it never touches the fans or saved preferences.
@MainActor
enum SnapshotRenderer {
    static func run(outputDirectory: URL, delay: TimeInterval) {
        let state = AppState.shared
        state.showModeForSnapshot(.cool)
        // Show a typical menu bar setup rather than whatever is saved (not persisted in snapshot mode).
        state.menuBarItems = MenuBarDensity.balanced.items
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        writeModeCurves(to: outputDirectory)
        if delay > 0 {
            print("Collecting \(Int(delay))s of readings for the history chart…")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            for language in [AppLanguage.en, .zh] {
                state.language = language
                for isDark in [false, true] {
                    let suffix = "\(language.rawValue)-\(isDark ? "dark" : "light")"
                    render(PopoverSnapshot(appState: state, isDark: isDark),
                           to: outputDirectory.appendingPathComponent("popover-\(suffix).png"))
                    render(WindowSnapshot(appState: state, isDark: isDark),
                           to: outputDirectory.appendingPathComponent("window-\(suffix).png"))
                }
            }
            print("Wrote README images to \(outputDirectory.path)")
            exit(0)
        }
    }

    private static func render<V: View>(_ view: V, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        renderer.isOpaque = false
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            print("Couldn't render \(url.lastPathComponent)")
            return
        }
        try? png.write(to: url)
    }

    // MARK: - Mode curves (SVG)

    /// One SVG per mode, drawn from the same profiles the app uses. Mid-tone colors so a single file
    /// reads on both GitHub's light and dark themes.
    private static func writeModeCurves(to directory: URL) {
        for mode in [FanControlMode.auto, .cool, .chill, .manual] {
            let svg = modeCurveSVG(mode)
            try? svg.write(to: directory.appendingPathComponent("mode-\(mode.rawValue).svg"), atomically: true, encoding: .utf8)
        }
    }

    /// Drawn like the in-app chart: sketched axes with arrowheads, curves inked twice with a slight tremor,
    /// and a red dimension line over the climb to full speed.
    private static func modeCurveSVG(_ mode: FanControlMode) -> String {
        let width = 160.0, height = 80.0, left = 8.0, right = 12.0, top = 9.0, bottom = 18.0
        let accent = "#3E7FC4", hot = "#D4572A", muted = "#8B9292"
        func x(_ celsius: Double) -> Double {
            left + (celsius - FanCurveChart.minCelsius) / (FanCurveChart.maxCelsius - FanCurveChart.minCelsius) * (width - left - right)
        }
        func y(_ ratio: Double) -> Double { height - bottom - min(max(ratio, 0), 1) * (height - top - bottom) }
        func f(_ v: Double) -> String { String(format: "%.1f", v) }

        func samples(_ curve: LinearCurve) -> [(Double, Double)] {
            stride(from: FanCurveChart.minCelsius, through: FanCurveChart.maxCelsius + 0.001, by: 1).map {
                (x($0), y(curve($0)))
            }
        }
        func tremble(_ points: [(Double, Double)], seed: UInt64, amp: CGFloat, every: Int) -> [(Double, Double)] {
            Sketch.tremble(points.map { CGPoint(x: $0.0, y: $0.1) }, seed: seed, amp: amp, every: every)
                .map { (Double($0.x), Double($0.y)) }
        }
        func arrow(tipX: Double, tipY: Double, angle: Double, size: Double = 4) -> String {
            let a1 = angle - 0.45, a2 = angle + 0.45
            return "M\(f(tipX - size * cos(a1))) \(f(tipY - size * sin(a1))) L\(f(tipX)) \(f(tipY)) L\(f(tipX - size * cos(a2))) \(f(tipY - size * sin(a2)))"
        }
        let pencil = "fill=\"none\" stroke-width=\"1\" stroke-linecap=\"round\" stroke-linejoin=\"round\""
        /// A curve inked twice: a firm stroke, then a lighter pass slightly off it.
        func ink(_ points: [(Double, Double)], _ color: String, seed: String, from: Int, to: Int) -> String {
            let firm = tremble(points, seed: Sketch.seed(seed), amp: 0.5, every: 7)
            let light = tremble(points, seed: Sketch.seed(seed) &+ 11, amp: 1.0, every: 5)
            return "\n<path d=\"\(smoothSVGPath(firm, from: from, to: to))\" stroke=\"\(color)\" fill=\"none\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
                + "\n<path d=\"\(smoothSVGPath(light, from: from, to: to))\" stroke=\"\(color)\" stroke-opacity=\"0.4\" fill=\"none\" stroke-width=\"0.8\" stroke-linecap=\"round\"/>"
        }

        // Axes with arrowheads.
        let x0 = left, y0 = y(0), xEnd = width - 4, yEnd = top - 5
        var body = """
        <path d="M\(f(x0)) \(f(y0)) Q\(f((x0 + xEnd) / 2)) \(f(y0 + 0.8)) \(f(xEnd)) \(f(y0 - 0.3)) \(arrow(tipX: xEnd, tipY: y0 - 0.3, angle: 0))" stroke="\(muted)" \(pencil)/>
        <path d="M\(f(x0)) \(f(y0 + 2)) Q\(f(x0 - 0.7)) \(f((y0 + yEnd) / 2)) \(f(x0 + 0.2)) \(f(yEnd)) \(arrow(tipX: x0 + 0.2, tipY: yEnd, angle: -Double.pi / 2))" stroke="\(muted)" \(pencil)/>
        """
        // macOS Auto as measured: the line itself in Auto, a dashed reference behind the curve modes.
        let autoPoints = samples(FanModeProfile.autoReference)
        switch mode {
        case .auto:
            body += ink(autoPoints, muted, seed: "curve.auto", from: 0, to: autoPoints.count - 1)
        case .cool, .chill:
            body += "\n<path d=\"\(smoothSVGPath(autoPoints, from: 0, to: autoPoints.count - 1))\" stroke=\"\(muted)\" stroke-opacity=\"0.7\" stroke-dasharray=\"3 3\" fill=\"none\" stroke-width=\"1\" stroke-linecap=\"round\"/>"
            let profile = mode == .cool ? FanModeProfile.cool : FanModeProfile.chill
            let full = profile.curve.points.first(where: { $0.y >= 0.999 })?.x ?? FanCurveChart.maxCelsius
            let xa = x(profile.setpoint), xb = x(full), dimY = y0 + 8
            // Extension lines down from the curve, then the dimension line between them.
            for (celsius, xx) in [(profile.setpoint, xa), (full, xb)] {
                body += "\n<line x1=\"\(f(xx))\" y1=\"\(f(y(profile.curve(celsius)) + 3))\" x2=\"\(f(xx))\" y2=\"\(f(dimY + 3))\" stroke=\"\(muted)\" stroke-width=\"0.7\" stroke-dasharray=\"2 2\"/>"
            }
            body += "\n<path d=\"M\(f(xa)) \(f(dimY)) L\(f(xb)) \(f(dimY)) \(arrow(tipX: xa, tipY: dimY, angle: .pi, size: 3.5)) \(arrow(tipX: xb, tipY: dimY, angle: 0, size: 3.5))\" stroke=\"\(hot)\" \(pencil)/>"
            let points = samples(profile.curve)
            let split = Int((profile.setpoint - FanCurveChart.minCelsius).rounded())
            body += ink(points, accent, seed: "curve." + mode.rawValue, from: 0, to: split)
            body += ink(points, hot, seed: "curve." + mode.rawValue, from: split, to: points.count - 1)
        case .manual:
            let line = [(x(40), y(0.45)), (x(105), y(0.45))]
            body += "\n<path d=\"M\(f(line[0].0)) \(f(line[0].1)) Q\(f(x(72))) \(f(y(0.45) + 0.9)) \(f(line[1].0)) \(f(line[1].1))\" stroke=\"\(accent)\" fill=\"none\" stroke-width=\"2\" stroke-linecap=\"round\"/>"
            body += "\n<circle cx=\"\(f(x(72)))\" cy=\"\(f(y(0.45)))\" r=\"2.6\" fill=\"\(accent)\"/>"
            body += "\n<circle cx=\"\(f(x(72)))\" cy=\"\(f(y(0.45)))\" r=\"5.5\" fill=\"none\" stroke=\"\(accent)\" stroke-width=\"0.9\"/>"
        }
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(Int(width)) \(Int(height))" width="\(Int(width))" height="\(Int(height))">
        \(body)
        </svg>

        """
    }

    /// Catmull-Rom through `points[from...to]` as cubic Béziers (same smoothing as the in-app chart).
    private static func smoothSVGPath(_ points: [(Double, Double)], from: Int, to: Int) -> String {
        func f(_ v: Double) -> String { String(format: "%.1f", v) }
        var d = "M\(f(points[from].0)) \(f(points[from].1))"
        for i in from..<to {
            let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
            let lo = min(p1.1, p2.1), hi = max(p1.1, p2.1)  // no overshoot at kinks, as in the app
            let c1 = (p1.0 + (p2.0 - p0.0) / 6, min(max(p1.1 + (p2.1 - p0.1) / 6, lo), hi))
            let c2 = (p2.0 - (p3.0 - p1.0) / 6, min(max(p2.1 - (p3.1 - p1.1) / 6, lo), hi))
            d += " C\(f(c1.0)) \(f(c1.1)) \(f(c2.0)) \(f(c2.1)) \(f(p2.0)) \(f(p2.1))"
        }
        return d
    }
}

/// The popover as it appears under the menu bar: rounded, with a hairline border.
private struct PopoverSnapshot: View {
    @ObservedObject var appState: AppState
    let isDark: Bool

    var body: some View {
        let theme = MmTheme(isDark: isDark)
        MenuBarPopoverView(appState: appState, onOpenWindow: {})
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.border, lineWidth: 1))
            .padding(8)
            .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

/// The main window with drawn traffic lights, since an offscreen render has no window chrome.
private struct WindowSnapshot: View {
    @ObservedObject var appState: AppState
    let isDark: Bool

    var body: some View {
        let theme = MmTheme(isDark: isDark)
        MainWindowView(appState: appState)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 8) {
                    Circle().fill(Color(red: 1.00, green: 0.37, blue: 0.34))
                    Circle().fill(Color(red: 1.00, green: 0.74, blue: 0.18))
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25))
                }
                .frame(width: 52, height: 12)
                .padding(.leading, 14)
                .padding(.top, 13)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.border, lineWidth: 1))
            .padding(8)
            .environment(\.colorScheme, isDark ? .dark : .light)
    }
}
