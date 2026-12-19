import AppKit

/// One reading the menu bar can show. Shown in this (declaration) order, whatever order they were picked in.
public enum MenuBarItem: String, CaseIterable, Sendable {
    case cpu, memory, cpuTemp, gpuTemp, fanRPM, power, network, mode
}

/// Quick presets kept from the old S / M / L switch.
public enum MenuBarDensity: String, CaseIterable, Sendable {
    case compact   // 52°C
    case balanced  // CPU 23%  52°C
    case full      // CPU 23%  MEM 61%  52°C

    var items: Set<MenuBarItem> {
        switch self {
        case .compact: return [.cpuTemp]
        case .balanced: return [.cpu, .cpuTemp]
        case .full: return [.cpu, .memory, .cpuTemp]
        }
    }
}

/// The readings one menu bar string is built from; nil means "no reading".
struct MenuBarValues {
    var cpu: Int
    var memory: Int
    var cpuTemp: Int?
    var gpuTemp: Int?
    var fanRPM: Int?
    var watts: Int?
    /// Bytes per second.
    var download: Double?
    var upload: Double?
    var mode: String
}

/// Network rates in decimal units (1 K = 1000 B/s), as Activity Monitor shows them: one decimal below 10,
/// whole numbers above, so a rate is never more than three digits.
enum ByteRateFormat {
    static func parts(_ bytesPerSecond: Double) -> (number: String, unit: String) {
        var value = max(bytesPerSecond, 0) / 1000
        for unit in ["K", "M"] {
            if value < 9.95 { return (String(format: "%.1f", value), unit) }
            if value < 999.5 { return (String(format: "%.0f", value), unit) }
            value /= 1000
        }
        return (String(format: value < 9.95 ? "%.1f" : "%.0f", value), "G")
    }

    /// Menu bar form: "1.2M", "340K"; FIGURE DASHes with no reading yet.
    static func compact(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond else { return String(repeating: "\u{2012}", count: 3) }
        let (number, unit) = parts(bytesPerSecond)
        return number + unit
    }

    /// Popover / window form, always 8 characters for a monospaced font: "1.2 MB/s", " 34 KB/s".
    static func full(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond else { return "  -- B/s" }
        let (number, unit) = parts(bytesPerSecond)
        return String(repeating: " ", count: max(0, 3 - number.count)) + number + " \(unit)B/s"
    }
}

enum MenuBarFormat {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
    /// Menu bar items wider than this tend to end up hidden behind the notch.
    static let notchFriendlyWidth: CGFloat = 170

    /// The status item's text. Numbers are padded with FIGURE SPACE (U+2007, exactly one digit wide in the
    /// monospaced-digit font) and a missing reading uses FIGURE DASH (U+2012), so 9 → 19 → 99 doesn't change
    /// the width. Network rates are padded by kerning instead (see `rateCell`).
    static func attributedText(_ items: Set<MenuBarItem>, _ v: MenuBarValues) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let result = NSMutableAttributedString()
        for item in MenuBarItem.allCases where items.contains(item) {
            if result.length > 0 { result.append(NSAttributedString(string: "  ", attributes: attributes)) }
            if item == .network {
                result.append(NSAttributedString(string: "↓", attributes: attributes))
                result.append(rateCell(v.download))
                result.append(NSAttributedString(string: " ↑", attributes: attributes))
                result.append(rateCell(v.upload))
            } else {
                result.append(NSAttributedString(string: plainText(item, v), attributes: attributes))
            }
        }
        return result
    }

    private static func plainText(_ item: MenuBarItem, _ v: MenuBarValues) -> String {
        func pad(_ value: Int?, _ digits: Int) -> String {
            guard let value else { return String(repeating: "\u{2012}", count: digits) }
            let text = String(value)
            return String(repeating: "\u{2007}", count: max(0, digits - text.count)) + text
        }
        switch item {
        case .cpu: return "CPU \(pad(v.cpu, 2))%"
        case .memory: return "MEM \(pad(v.memory, 2))%"
        case .cpuTemp: return "\(pad(v.cpuTemp, 2))°C"
        case .gpuTemp: return "GPU \(pad(v.gpuTemp, 2))°"
        case .fanRPM: return "\(pad(v.fanRPM, 4))rpm"
        case .power: return "\(pad(v.watts, 2))W"
        case .network: return "↓\(ByteRateFormat.compact(v.download)) ↑\(ByteRateFormat.compact(v.upload))"
        case .mode: return v.mode
        }
    }

    /// A rate such as "1.2M", widened by kerning its last character to the width of the widest rate:
    /// the decimal point and the unit letters aren't digit-width, so "1.2M" → "340K" would otherwise
    /// shift whatever follows.
    private static func rateCell(_ bytesPerSecond: Double?) -> NSAttributedString {
        let text = ByteRateFormat.compact(bytesPerSecond)
        let cell = NSMutableAttributedString(string: text, attributes: [.font: font])
        let padding = rateCellWidth - width(of: text)
        if padding > 0.01 {
            cell.addAttribute(.kern, value: padding, range: NSRange(location: cell.length - 1, length: 1))
        }
        return cell
    }

    private static let rateCellWidth: CGFloat = {
        let samples = ["K", "M", "G"].flatMap { ["8.8" + $0, "888" + $0] } + [ByteRateFormat.compact(nil)]
        return samples.map(width(of:)).max() ?? 0
    }()

    /// Width of the gauge icon to the left of the text.
    static let iconWidth: CGFloat = 18

    /// Fixed status item width: the widest text these items can produce plus the icon, so neighbouring
    /// menu bar icons never shift as numbers change.
    static func statusItemWidth(_ items: Set<MenuBarItem>, modeNames: [String]) -> CGFloat {
        let widestMode = modeNames.max { width(of: $0) < width(of: $1) } ?? ""
        let widest = attributedText(items, MenuBarValues(cpu: 100, memory: 99, cpuTemp: 99, gpuTemp: 99,
                                                         fanRPM: 9999, watts: 100, download: 0, upload: 0,
                                                         mode: widestMode))
        let textWidth = items.isEmpty ? 0 : width(of: " ") + widest.size().width
        return ceil(textWidth + iconWidth + 10)
    }

    private static func width(of text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    // MARK: - Icon (a template image, so it follows the light/dark menu bar)

    static let gaugeIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineCap(.round)
            let center = CGPoint(x: 9, y: 9)
            ctx.setLineWidth(1.6)
            for (start, end) in [(140.0, 200.0), (222.0, 282.0), (304.0, 364.0)] {
                ctx.beginPath()
                ctx.addArc(center: center, radius: 6.8, startAngle: start * .pi / 180,
                           endAngle: end * .pi / 180, clockwise: false)
                ctx.strokePath()
            }
            ctx.addEllipse(in: CGRect(x: 7, y: 7, width: 4, height: 4))
            ctx.fillPath()
            let angle = 325.0 * CGFloat.pi / 180
            ctx.setLineWidth(1.5)
            ctx.beginPath()
            ctx.move(to: center)
            ctx.addLine(to: CGPoint(x: 9 + 4.4 * cos(angle), y: 9 + 4.4 * sin(angle)))
            ctx.strokePath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "MmToolBox"
        return image
    }()
}
