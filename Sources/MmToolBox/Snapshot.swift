import AppKit
import SwiftUI

/// Developer tool behind `MmToolBox --snapshot <dir> [secondsOfHistory]`: renders the popover and the main
/// window to PNG (English/Chinese × light/dark, 2×) from live readings, the archive and compress windows
/// showing a made-up sample archive, and the four mode curves to SVG, for the README. Runs with `AppState.isSnapshotMode`, so it never touches the fans or saved preferences.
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
        // A run-loop timer, not a main-queue block: the toolbox windows wait for work that reports back on
        // the main queue, which a block already running there would hold up.
        Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated {
            for language in [AppLanguage.en, .zh] {
                state.language = language
                for isDark in [false, true] {
                    let suffix = "\(language.rawValue)-\(isDark ? "dark" : "light")"
                    render(PopoverSnapshot(appState: state, isDark: isDark),
                           to: outputDirectory.appendingPathComponent("popover-\(suffix).png"))
                    render(WindowSnapshot(appState: state, isDark: isDark),
                           to: outputDirectory.appendingPathComponent("window-\(suffix).png"))
                }
                renderToolbox(language, state: state, to: outputDirectory)
            }
            print("Wrote README images to \(outputDirectory.path)")
            exit(0)
        } }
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

    // MARK: - Toolbox windows

    /// The archive and compress windows, filled from a sample folder made up here (so nothing of the
    /// user's own shows) and zipped with the app's own compressor.
    private static func renderToolbox(_ language: AppLanguage, state: AppState, to directory: URL) {
        let zh = language == .zh
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("MmToolBox-snapshot-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let kit = zh ? "设计素材" : "Design kit"
        let sample = work.appendingPathComponent(kit, isDirectory: true)
        let files: [(String, Int, Int)] = zh
            ? [("品牌/logo.svg", 18_400, 3), ("品牌/logo-深色.svg", 18_900, 3), ("品牌/配色.pdf", 412_000, 9),
               ("照片/封面.jpg", 2_480_000, 12), ("照片/团队合影.jpg", 3_150_000, 12), ("照片/办公室.heic", 1_720_000, 14),
               ("字体/Inter-Regular.otf", 310_000, 20), ("字体/Inter-Bold.otf", 318_000, 20), ("说明.md", 4_200, 2)]
            : [("Brand/logo.svg", 18_400, 3), ("Brand/logo-dark.svg", 18_900, 3), ("Brand/colors.pdf", 412_000, 9),
               ("Photos/cover.jpg", 2_480_000, 12), ("Photos/team.jpg", 3_150_000, 12), ("Photos/office.heic", 1_720_000, 14),
               ("Fonts/Inter-Regular.otf", 310_000, 20), ("Fonts/Inter-Bold.otf", 318_000, 20), ("README.md", 4_200, 2)]
        let calendar = Calendar(identifier: .gregorian)
        for (path, size, day) in files {
            let url = sample.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: Data(count: size))
            let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 10, minute: 24 + day))!
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        let folderDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 16, minute: 5))!
        for folder in Set(files.map { ($0.0 as NSString).deletingLastPathComponent }) {
            let url = folder.isEmpty ? sample : sample.appendingPathComponent(folder)
            try? FileManager.default.setAttributes([.modificationDate: folderDate], ofItemAtPath: url.path)
        }
        try? FileManager.default.setAttributes([.modificationDate: folderDate], ofItemAtPath: sample.path)
        let zip = work.appendingPathComponent(kit + ".zip")
        guard let scan = try? CompressEngine.scan([sample], excludingClutter: true, cancel: CancelToken()),
              (try? CompressEngine.compress(scan, to: zip, format: .zip, password: nil, encryption: .aes256,
                                            cancel: CancelToken(), progress: { _ in })) != nil else {
            print("Couldn't make the sample archive")
            return
        }
        let downloads = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")

        // Archive window: Brand and Photos open, the dark logo unticked, the cover focused.
        let archive = ArchiveSession(url: zip)
        waitUntil { archive.phase != .loading }
        guard archive.phase == .ready else {
            print("Couldn't open the sample archive")
            return
        }
        archive.destination = downloads
        func node(_ name: String) -> Int? { archive.nodes.firstIndex { $0.name == name } }
        for folder in zh ? ["品牌", "照片"] : ["Brand", "Photos"] {
            if let id = node(folder) { archive.setExpanded(id, true) }
        }
        if let id = node(zh ? "logo-深色.svg" : "logo-dark.svg") { archive.toggleChecked(id) }
        if let id = node(zh ? "字体" : "Fonts") { archive.toggleChecked(id) }
        archive.focused = node(zh ? "封面.jpg" : "cover.jpg")

        // Compress window: a folder and a note, going into a password-protected zip.
        let compress = CompressSession(sources: [sample.appendingPathComponent(zh ? "照片" : "Photos"),
                                                 sample.appendingPathComponent(zh ? "说明.md" : "README.md")]) {
            state.t.defaultArchiveName
        }
        compress.folderLabelOverride = "~/Desktop/\(kit)"
        compress.destination = downloads
        compress.format = .zip
        compress.usesPassword = true
        compress.password = "sample"
        waitUntil { compress.scanState == .ready }

        for isDark in [false, true] {
            let suffix = "\(language.rawValue)-\(isDark ? "dark" : "light")"
            renderWindow(ArchiveView(session: archive, appState: state), size: NSSize(width: 640, height: 470),
                         isDark: isDark, to: directory.appendingPathComponent("archive-\(suffix).png"))
            renderWindow(CompressView(session: compress, appState: state), size: NSSize(width: 580, height: 500),
                         isDark: isDark, to: directory.appendingPathComponent("compress-\(suffix).png"))
        }
        archive.close()
        compress.close()
    }

    private static func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(20)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    /// Windows with text fields go through a real (never shown) window: ImageRenderer can't draw AppKit
    /// controls. Drawn at 2× with the same chrome as the main window's snapshot.
    private static func renderWindow<V: View>(_ view: V, size: NSSize, isDark: Bool, to url: URL) {
        let theme = MmTheme(isDark: isDark)
        let framed = view
            .frame(width: size.width, height: size.height)
            .modifier(WindowChrome(theme: theme))
            .environment(\.colorScheme, isDark ? .dark : .light)
        let outer = NSSize(width: size.width + 16, height: size.height + 16)
        let hosting = NSHostingView(rootView: framed)
        hosting.frame = NSRect(origin: .zero, size: outer)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(outer.width * 2),
                                            pixelsHigh: Int(outer.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = outer
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        window.close()
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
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
        MainWindowView(appState: appState)
            .modifier(WindowChrome(theme: MmTheme(isDark: isDark)))
            .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

/// Traffic lights, rounded corners and a hairline border, as a window has on screen.
private struct WindowChrome: ViewModifier {
    let theme: MmTheme

    func body(content: Content) -> some View {
        content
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
    }
}
