#!/usr/bin/env swift
// Draws the MmToolBox icon, a gauge drawn as on a drafting sheet, and writes it as an .icns (and optionally
// an SVG with the same drawing, for the README).
//   swift scripts/generate_icon.swift <out.icns> [light|dark] [out.svg]
// light: pencil on drafting paper (the main icon, shown in Finder and on GitHub).
// dark:  white lines on blueprint blue (the Dock icon while the Mac is in dark mode).
import AppKit
import CoreGraphics
import Foundation

struct RGBA {
    let hex: UInt32
    var alpha: CGFloat = 1

    var cg: CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
    var svg: String { String(format: "#%06X", hex) }
    func with(_ a: CGFloat) -> RGBA { RGBA(hex: hex, alpha: a) }
}

struct Palette {
    let sheet, gridMinor, gridMajor, ink, soft, needle, red, rim: RGBA

    static let light = Palette(
        sheet: RGBA(hex: 0xF5F1E6), gridMinor: RGBA(hex: 0x4682BE, alpha: 0.14), gridMajor: RGBA(hex: 0x4682BE, alpha: 0.30),
        ink: RGBA(hex: 0x27303B), soft: RGBA(hex: 0x27303B, alpha: 0.55), needle: RGBA(hex: 0x1F5FA8),
        red: RGBA(hex: 0xC4432A), rim: RGBA(hex: 0x27303B, alpha: 0.45))
    static let dark = Palette(
        sheet: RGBA(hex: 0x1C4A80), gridMinor: RGBA(hex: 0xFFFFFF, alpha: 0.07), gridMajor: RGBA(hex: 0xFFFFFF, alpha: 0.17),
        ink: RGBA(hex: 0xF0F6FF), soft: RGBA(hex: 0xDCEAFF, alpha: 0.62), needle: RGBA(hex: 0xA9DCFF),
        red: RGBA(hex: 0xFF9C7E), rim: RGBA(hex: 0x0E2B4D, alpha: 0.9))
}

/// The drawing, in a 120×120 space with y pointing down, as a list of strokes both renderers understand.
enum Mark {
    case line(CGPoint, CGPoint, RGBA, CGFloat, dash: [CGFloat])
    /// Clockwise on screen from `start` to `end` degrees, optionally nudged by `offset` (a second pencil pass).
    case arc(radius: CGFloat, start: CGFloat, end: CGFloat, RGBA, CGFloat, offset: CGSize)
    case circle(radius: CGFloat, fill: RGBA?, stroke: RGBA?, CGFloat)
}

let center = CGPoint(x: 60, y: 60)
let squircle = CGRect(x: 10, y: 10, width: 100, height: 100)
let cornerRadius: CGFloat = 22.5

func polar(_ r: CGFloat, _ deg: CGFloat) -> CGPoint {
    CGPoint(x: center.x + r * cos(deg * .pi / 180), y: center.y + r * sin(deg * .pi / 180))
}

func marks(_ p: Palette) -> [Mark] {
    var m: [Mark] = []
    // Six gauge segments, each gone over twice; the last is the red-pencil climb to full speed.
    let segments: [(CGFloat, CGFloat)] = [(141, 169), (187, 215), (233, 261), (279, 307), (325, 353), (371, 399)]
    for (i, s) in segments.enumerated() {
        let color = i == segments.count - 1 ? p.red : p.ink
        m.append(.arc(radius: 34, start: s.0, end: s.1, color, 5.2, offset: .zero))
        m.append(.arc(radius: 34, start: s.0, end: s.1, color.with(0.35), 1.3, offset: CGSize(width: 0.9, height: -0.7)))
    }
    // Centerlines through the hub, dash-dot as on an engineering drawing.
    let dash: [CGFloat] = [7, 2, 1.5, 2]
    m.append(.line(CGPoint(x: 38, y: 60), CGPoint(x: 82, y: 60), p.soft, 0.9, dash: dash))
    m.append(.line(CGPoint(x: 60, y: 38), CGPoint(x: 60, y: 82), p.soft, 0.9, dash: dash))
    // Hub, a lighter pass on its upper left, needle and cap.
    m.append(.circle(radius: 13.5, fill: p.sheet, stroke: p.ink, 1.7))
    m.append(.arc(radius: 13.5, start: 185, end: 265, p.ink.with(0.3), 0.8, offset: CGSize(width: 0.8, height: 0.6)))
    m.append(.line(center, polar(11, 337), p.needle, 2.6, dash: []))
    m.append(.circle(radius: 2.8, fill: p.ink, stroke: nil, 0))
    // A small dimension line under the gauge.
    let y: CGFloat = 91
    m.append(.line(CGPoint(x: 49, y: y), CGPoint(x: 71, y: y), p.red, 1.3, dash: []))
    for (tip, dir) in [(CGPoint(x: 49, y: y), CGFloat(1)), (CGPoint(x: 71, y: y), -1)] {
        m.append(.line(tip, CGPoint(x: tip.x + 3 * dir, y: y - 2.4), p.red, 1.3, dash: []))
        m.append(.line(tip, CGPoint(x: tip.x + 3 * dir, y: y + 2.4), p.red, 1.3, dash: []))
    }
    return m
}

// MARK: - CoreGraphics

func renderPNG(_ p: Palette, size px: Int, to url: URL) throws {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw NSError(domain: "GenerateIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGContext"])
    }
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Flip to the 120×120 top-left design space.
    let scale = CGFloat(px) / 120
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: scale, y: -scale)
    let shell = CGPath(roundedRect: squircle, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Sheet with a drop shadow underneath.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -2.5 * scale), blur: 3.5 * scale, color: RGBA(hex: 0, alpha: 0.25).cg)
    ctx.addPath(shell)
    ctx.setFillColor(p.sheet.cg)
    ctx.fillPath()
    ctx.restoreGState()

    // Grid paper and the ruled inner frame.
    ctx.saveGState()
    ctx.addPath(shell)
    ctx.clip()
    ctx.setLineWidth(0.5)
    for v in stride(from: CGFloat(10), through: 110, by: 5) {
        ctx.setStrokeColor((Int(v - 10) % 25 == 0 ? p.gridMajor : p.gridMinor).cg)
        ctx.strokeLineSegments(between: [CGPoint(x: v, y: 10), CGPoint(x: v, y: 110), CGPoint(x: 10, y: v), CGPoint(x: 110, y: v)])
    }
    ctx.restoreGState()
    ctx.addPath(CGPath(roundedRect: squircle.insetBy(dx: 6, dy: 6), cornerWidth: 17, cornerHeight: 17, transform: nil))
    ctx.setStrokeColor(p.soft.with(p.soft.alpha * 0.7).cg)
    ctx.setLineWidth(0.8)
    ctx.strokePath()

    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    for mark in marks(p) {
        switch mark {
        case let .line(a, b, color, width, dash):
            ctx.setLineDash(phase: 0, lengths: dash)
            ctx.setStrokeColor(color.cg)
            ctx.setLineWidth(width)
            ctx.strokeLineSegments(between: [a, b])
            ctx.setLineDash(phase: 0, lengths: [])
        case let .arc(radius, start, end, color, width, offset):
            ctx.beginPath()
            ctx.addArc(center: CGPoint(x: center.x + offset.width, y: center.y + offset.height), radius: radius,
                       startAngle: start * .pi / 180, endAngle: end * .pi / 180, clockwise: false)
            ctx.setStrokeColor(color.cg)
            ctx.setLineWidth(width)
            ctx.strokePath()
        case let .circle(radius, fill, stroke, width):
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            if let fill {
                ctx.setFillColor(fill.cg)
                ctx.fillEllipse(in: rect)
            }
            if let stroke {
                ctx.setStrokeColor(stroke.cg)
                ctx.setLineWidth(width)
                ctx.strokeEllipse(in: rect)
            }
        }
    }

    // Rim last, so the edge holds on any background (the paper icon would vanish on white without it).
    ctx.addPath(CGPath(roundedRect: squircle.insetBy(dx: 0.45, dy: 0.45), cornerWidth: cornerRadius - 0.45,
                       cornerHeight: cornerRadius - 0.45, transform: nil))
    ctx.setStrokeColor(p.rim.cg)
    ctx.setLineWidth(0.9)
    ctx.strokePath()

    guard let cgImage = ctx.makeImage() else {
        throw NSError(domain: "GenerateIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to make CGImage"])
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    rep.size = NSSize(width: px, height: px)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "GenerateIcon", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try png.write(to: url)
}

// MARK: - SVG

func svg(_ p: Palette) -> String {
    func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
    func paint(_ c: RGBA, _ attr: String) -> String {
        c.alpha < 1 ? "\(attr)=\"\(c.svg)\" \(attr)-opacity=\"\(f(c.alpha))\"" : "\(attr)=\"\(c.svg)\""
    }
    var grid = ""
    for v in stride(from: CGFloat(10), through: 110, by: 5) {
        let c = Int(v - 10) % 25 == 0 ? p.gridMajor : p.gridMinor
        grid += "\n    <path d=\"M\(f(v)) 10V110M10 \(f(v))H110\" \(paint(c, "stroke")) stroke-width=\"0.5\"/>"
    }
    var body = ""
    for mark in marks(p) {
        switch mark {
        case let .line(a, b, color, width, dash):
            let d = dash.isEmpty ? "" : " stroke-dasharray=\"\(dash.map { f($0) }.joined(separator: " "))\""
            body += "\n  <line x1=\"\(f(a.x))\" y1=\"\(f(a.y))\" x2=\"\(f(b.x))\" y2=\"\(f(b.y))\" \(paint(color, "stroke")) stroke-width=\"\(f(width))\" stroke-linecap=\"round\"\(d)/>"
        case let .arc(radius, start, end, color, width, offset):
            let s = polar(radius, start), e = polar(radius, end)
            body += "\n  <path d=\"M \(f(s.x + offset.width)) \(f(s.y + offset.height)) A \(f(radius)) \(f(radius)) 0 0 1 \(f(e.x + offset.width)) \(f(e.y + offset.height))\" fill=\"none\" \(paint(color, "stroke")) stroke-width=\"\(f(width))\" stroke-linecap=\"round\"/>"
        case let .circle(radius, fill, stroke, width):
            let fillAttr = fill.map { paint($0, "fill") } ?? "fill=\"none\""
            let strokeAttr = stroke.map { "\(paint($0, "stroke")) stroke-width=\"\(f(width))\"" } ?? ""
            body += "\n  <circle cx=\"60\" cy=\"60\" r=\"\(f(radius))\" \(fillAttr) \(strokeAttr)/>"
        }
    }
    return """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" width="1024" height="1024">
      <defs>
        <clipPath id="sheet"><rect x="10" y="10" width="100" height="100" rx="\(f(cornerRadius))"/></clipPath>
        <filter id="shadow" x="-10%" y="-10%" width="120%" height="125%">
          <feDropShadow dx="0" dy="2.5" stdDeviation="3" flood-color="#000000" flood-opacity="0.22"/>
        </filter>
      </defs>
      <rect x="10" y="10" width="100" height="100" rx="\(f(cornerRadius))" \(paint(p.sheet, "fill")) filter="url(#shadow)"/>
      <g clip-path="url(#sheet)">\(grid)
      </g>
      <rect x="16" y="16" width="88" height="88" rx="17" fill="none" \(paint(p.soft.with(p.soft.alpha * 0.7), "stroke")) stroke-width="0.8"/>\(body)
      <rect x="10.45" y="10.45" width="99.1" height="99.1" rx="\(f(cornerRadius - 0.45))" fill="none" \(paint(p.rim, "stroke")) stroke-width="0.9"/>
    </svg>

    """
}

// MARK: - Main

let args = CommandLine.arguments
let outURL = URL(fileURLWithPath: args.count > 1 ? args[1] : "Resources/AppIcon.icns")
let palette = (args.count > 2 && args[2] == "dark") ? Palette.dark : Palette.light
let fm = FileManager.default
try fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

if args.count > 3 {
    try svg(palette).write(to: URL(fileURLWithPath: args[3]), atomically: true, encoding: .utf8)
}

let tmpDir = fm.temporaryDirectory.appendingPathComponent("mm-icon-\(UUID().uuidString)")
let iconsetDir = tmpDir.appendingPathComponent("AppIcon.iconset")
try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmpDir) }

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]
for (name, size) in entries {
    try renderPNG(palette, size: size, to: iconsetDir.appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir.path, "-o", outURL.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    exit(proc.terminationStatus)
}
print("Generated \(outURL.path)")
