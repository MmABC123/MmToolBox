import SwiftUI

/// Design A: readouts, a 5-minute temperature + fan history, the fan slider and the toolbox in one fixed-size window.
public struct MainWindowView: View {
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    public init(appState: AppState) {
        self.appState = appState
    }

    private var theme: MmTheme { MmTheme(isDark: colorScheme == .dark) }

    public var body: some View {
        VStack(spacing: 0) {
            titleBar
            divider("top")
            VStack(alignment: .leading, spacing: 12) {
                MetricRow(appState: appState, theme: theme, valueSize: 20, spacing: 18, showsDetails: true)
                NetworkRow(appState: appState, theme: theme)
                InsightRow(appState: appState, theme: theme)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            divider("history")
            historySection
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            divider("fan")
            FanControlSection(appState: appState, theme: theme)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            divider("menubar")
            MenuBarSettingsSection(appState: appState, theme: theme)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            divider("toolbox")
            ToolboxSection(appState: appState, theme: theme)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            divider("footer")
            HStack(alignment: .bottom, spacing: 12) {
                FooterBar(appState: appState, theme: theme)
                    .padding(.bottom, 4)
                TitleBlock(appState: appState, theme: theme)
            }
            .padding(.leading, 18)
            .padding(.trailing, 9)
            .padding(.top, 12)
            .padding(.bottom, 9)
        }
        .frame(width: 440)
        .draftingSheet(theme, id: "window")
    }

    private func divider(_ id: String) -> some View {
        SketchDivider(theme: theme, id: "window." + id).padding(.horizontal, 9)
    }

    /// The window uses a transparent, full-size title bar; leave room for the traffic lights on the left.
    private var titleBar: some View {
        HStack(spacing: 10) {
            Spacer()
            LanguageToggle(appState: appState, theme: theme)
            Button {
                appState.isWindowPinned.toggle()
            } label: {
                Image(systemName: appState.isWindowPinned ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(appState.isWindowPinned ? theme.accent : theme.soft)
                    .frame(width: 22, height: 20)
            }
            .buttonStyle(.plain)
            .help(appState.t.pinWindow)
        }
        .padding(.leading, 80)
        .padding(.trailing, 18)
        .frame(height: 40)
    }

    private var historySection: some View {
        let t = appState.t
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(theme: theme, text: t.last5Minutes)
                Spacer()
                legend(.line(theme.terracotta), label: t.temperature)
                if appState.hasFans {
                    legend(.hatch(theme.accent), label: t.fan)
                }
                if appState.thermalHistory.contains(where: \.isThrottling) {
                    legend(.hatch(theme.terracotta), label: t.throttled)
                }
            }

            HistoryChart(
                temps: appState.tempHistory,
                fans: appState.fanHistory,
                thermal: appState.thermalHistory,
                fanMax: appState.maxFanRPM,
                capacity: AppState.historyCapacity,
                theme: theme
            )
            .frame(height: 96)

            HStack {
                Text(t.fiveMinutesAgo)
                Spacer()
                Text(t.now)
            }
            .font(MmFont.hand(11))
            .foregroundStyle(theme.soft)
        }
    }

    private enum LegendSwatch {
        case line(Color)
        case hatch(Color)
    }

    private func legend(_ swatch: LegendSwatch, label: String) -> some View {
        HStack(spacing: 4) {
            Canvas { context, size in
                let box = CGRect(origin: .zero, size: size)
                switch swatch {
                case .line(let color):
                    context.stroke(Sketch.line(from: CGPoint(x: 0, y: size.height / 2),
                                               to: CGPoint(x: size.width, y: size.height / 2), seed: Sketch.seed(label)),
                                   with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                case .hatch(let color):
                    context.drawLayer { layer in
                        layer.clip(to: Path(box))
                        layer.stroke(Sketch.hatch(box, spacing: 2.6), with: .color(color.opacity(0.8)), lineWidth: 0.8)
                    }
                    context.stroke(Path(box.insetBy(dx: 0.3, dy: 0.3)), with: .color(color), lineWidth: 0.6)
                }
            }
            .frame(width: 12, height: 7)
            Text(label)
                .font(MmFont.hand(11.5))
                .foregroundStyle(theme.soft)
        }
        .padding(.leading, 8)
    }
}

/// Temperature as a line (30–100 °C scale) over fan RPM as a filled area (0–max RPM scale),
/// with throttled periods shaded behind. The x-axis is fixed to `capacity` samples so the
/// timeline doesn't stretch while history fills up.
struct HistoryChart: View {
    let temps: [Double]
    let fans: [Double]
    let thermal: [ThermalLevel]
    let fanMax: Double
    let capacity: Int
    let theme: MmTheme

    var body: some View {
        Canvas { context, size in
            let slots = max(capacity - 1, 1)
            func x(_ index: Int, count: Int) -> CGFloat {
                size.width * CGFloat(capacity - count + index) / CGFloat(slots)
            }
            let full = CGRect(origin: .zero, size: size)

            // Throttled periods (thermal state serious or critical) cross-hatched in red pencil.
            let slotWidth = size.width / CGFloat(slots)
            var throttled = Path()
            for (index, level) in thermal.enumerated() where level.isThrottling {
                throttled.addRect(CGRect(x: x(index, count: thermal.count) - slotWidth / 2, y: 0,
                                         width: slotWidth + 0.5, height: size.height))
            }
            if !throttled.isEmpty {
                context.drawLayer { layer in
                    layer.clip(to: throttled)
                    layer.stroke(Sketch.hatch(full, spacing: 4), with: .color(theme.terracotta.opacity(0.35)), lineWidth: 0.6)
                    layer.stroke(Sketch.hatch(full, spacing: 4, reversed: true),
                                 with: .color(theme.terracotta.opacity(0.35)), lineWidth: 0.6)
                }
            }

            // Guide lines at 50 °C and 80 °C.
            for celsius in [50.0, 80.0] {
                let y = size.height * (1 - CGFloat((celsius - 30) / 70))
                var guide = Path()
                guide.move(to: CGPoint(x: 0, y: y))
                guide.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(guide, with: .color(theme.soft.opacity(0.6)),
                               style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                context.draw(
                    Text("\(Int(celsius))°").font(MmFont.hand(10.5)).foregroundColor(theme.soft),
                    at: CGPoint(x: size.width - 2, y: y - 8), anchor: .trailing
                )
            }

            // Fan RPM as a hatched area with an inked top edge.
            if fanMax > 0, fans.count > 1 {
                var area = Path(), edge = Path()
                area.move(to: CGPoint(x: x(0, count: fans.count), y: size.height))
                for (index, rpm) in fans.enumerated() {
                    let point = CGPoint(x: x(index, count: fans.count),
                                        y: size.height * (1 - CGFloat(min(max(rpm / fanMax, 0), 1))))
                    area.addLine(to: point)
                    if index == 0 { edge.move(to: point) } else { edge.addLine(to: point) }
                }
                area.addLine(to: CGPoint(x: x(fans.count - 1, count: fans.count), y: size.height))
                area.closeSubpath()
                context.drawLayer { layer in
                    layer.clip(to: area)
                    layer.stroke(Sketch.hatch(full, spacing: 3.5), with: .color(theme.accent.opacity(0.55)), lineWidth: 0.7)
                }
                context.stroke(edge, with: .color(theme.accent.opacity(0.85)),
                               style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))
            }

            // Temperature line, inked twice; skip samples with no reading.
            var line = Path()
            var penDown = false
            for (index, celsius) in temps.enumerated() {
                guard celsius > 0 else {
                    penDown = false
                    continue
                }
                let point = CGPoint(
                    x: x(index, count: temps.count),
                    y: size.height * (1 - CGFloat(min(max((celsius - 30) / 70, 0), 1)))
                )
                if penDown {
                    line.addLine(to: point)
                } else {
                    line.move(to: point)
                    penDown = true
                }
            }
            context.stroke(line, with: .color(theme.terracotta), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            context.stroke(line.offsetBy(dx: 0.4, dy: 0.9), with: .color(theme.terracotta.opacity(0.35)),
                           style: StrokeStyle(lineWidth: 0.7, lineCap: .round, lineJoin: .round))

            // Baseline.
            context.stroke(Sketch.line(from: CGPoint(x: 0, y: size.height - 0.5),
                                       to: CGPoint(x: size.width, y: size.height - 0.5), seed: Sketch.seed("history.base")),
                           with: .color(theme.ink.opacity(0.75)), lineWidth: 0.9)
        }
    }
}

/// The title block in the corner of every drawing: what this is, which mode it's in, today's date.
struct TitleBlock: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        let t = appState.t
        let mode: String
        switch appState.fanMode {
        case .auto: mode = t.auto
        case .cool: mode = t.cool
        case .chill: mode = t.chill
        case .manual: mode = t.manual
        }
        return VStack(spacing: 0) {
            cell("MMTOOLBOX · " + t.fan.uppercased(), bold: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            rule
            HStack(spacing: 0) {
                cell(mode.uppercased())
                    .frame(maxWidth: .infinity, alignment: .leading)
                SketchLineShape(seed: Sketch.seed("tb.v"))
                    .stroke(theme.border, lineWidth: 0.6)
                    .frame(width: 16, height: 1)
                    .rotationEffect(.degrees(90))
                    .frame(width: 1, height: 16)
                cell(Date.now.formatted(.iso8601.year().month().day()))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 168)
        .sketchBorder(theme.ink.opacity(0.8), id: "titleblock", lineWidth: 0.9)
    }

    private var rule: some View {
        SketchLineShape(seed: Sketch.seed("tb.h")).stroke(theme.border, lineWidth: 0.6).frame(height: 1)
    }

    private func cell(_ text: String, bold: Bool = false) -> some View {
        Text(text)
            .font(MmFont.mono(8.5, weight: bold ? .semibold : .regular))
            .tracking(0.8)
            .foregroundStyle(bold ? theme.ink : theme.soft)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
    }
}
