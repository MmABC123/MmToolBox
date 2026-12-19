import SwiftUI
import AppKit

// Building blocks shared by the menu bar popover and the main window.

/// A ruled pencil line between sections. `id` keeps each divider's wobble its own.
struct SketchDivider: View {
    let theme: MmTheme
    var id = "divider"

    var body: some View {
        SketchLineShape(seed: Sketch.seed(id))
            .stroke(theme.border.opacity(0.8), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            .frame(height: 3)
    }
}

/// A section heading, handwritten, as a draftsman titles a view.
struct SectionTitle: View {
    let theme: MmTheme
    let text: String

    var body: some View {
        Text(text)
            .font(MmFont.hand(15, bold: true))
            .foregroundStyle(theme.ink)
    }
}

/// Small tracked lettering for labels: CPU, PRESSURE, NETWORK.
struct LetteringLabel: View {
    let theme: MmTheme
    let text: String

    var body: some View {
        Text(text)
            .font(MmFont.lettering(9.5))
            .tracking(1.2)
            .foregroundStyle(theme.soft)
            .lineLimit(1)
    }
}

/// Big lettered value, small label, hatched meter.
struct MetricReadout: View {
    let theme: MmTheme
    let label: String
    let value: String
    let ratio: Double
    var valueColor: Color?
    var tint: Color?
    var valueSize: CGFloat = 15
    /// Optional extra line under the meter (kept below it so meters stay aligned across tiles).
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value)
                .font(MmFont.figure(valueSize))
                .foregroundStyle(valueColor ?? theme.ink)
            LetteringLabel(theme: theme, text: label)
            MmLinearMeter(theme: theme, ratio: ratio, tint: tint, id: "meter." + label)
            if let detail {
                Text(detail)
                    .font(MmFont.hand(11))
                    .foregroundStyle(theme.soft)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Thermal badge and interactive heat-source line. Renders nothing while the Mac is cool and idle.
struct InsightRow: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        let badge = appState.thermalBadge
        let source = appState.heatSource
        if badge != nil || source != nil {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if let badge {
                        let color = appState.thermalLevel.isThrottling ? theme.terracotta : theme.amber
                        HStack(spacing: 5) {
                            Text("!")
                                .font(MmFont.hand(12, bold: true))
                                .foregroundStyle(color)
                            Text(badge)
                                .font(MmFont.hand(12, bold: true))
                                .foregroundStyle(color)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .sketchBorder(color, id: "badge", lineWidth: 1)
                    }
                    if let source {
                        Button {
                            appState.isHeatSourceExpanded.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                (Text("\(appState.t.heatSource)  ")
                                    .font(MmFont.hand(12))
                                    .foregroundStyle(theme.soft)
                                + Text(source.name)
                                    .font(MmFont.mono(11, weight: .medium))
                                    .foregroundStyle(theme.ink)
                                + Text("  \(Int(source.cpuPercent.rounded()))%")
                                    .font(MmFont.mono(11))
                                    .foregroundStyle(theme.soft))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(appState.isHeatSourceExpanded ? "▴" : "▾")
                                    .font(MmFont.mono(10))
                                    .foregroundStyle(theme.soft)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }

                if appState.isHeatSourceExpanded && !appState.topProcesses.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(appState.topProcesses) { proc in
                            HStack(spacing: 6) {
                                Text(proc.name)
                                    .font(MmFont.mono(10.5, weight: .medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text("\(Int(proc.cpuPercent.rounded()))%")
                                    .font(MmFont.mono(10.5))
                                    .foregroundStyle(theme.soft)
                                if proc.isApplication {
                                    processAction(appState.t.switchToApp, color: theme.accent) {
                                        appState.activateProcess(proc)
                                    }
                                }
                                processAction(appState.t.quitProcess, color: theme.soft) {
                                    appState.terminateProcess(proc, force: false)
                                }
                                processAction(appState.t.forceQuitProcess, color: theme.terracotta) {
                                    appState.terminateProcess(proc, force: true)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .sketchBorder(theme.border, id: "processes", fill: theme.surface)
                }
            }
        }
    }

    private func processAction(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(MmFont.hand(11))
                .foregroundStyle(color)
                .padding(.horizontal, 5)
                .padding(.vertical, 0)
                .sketchBorder(color.opacity(0.7), id: "action." + title, lineWidth: 0.8)
        }
        .buttonStyle(.plain)
    }
}

/// The four readouts: CPU, memory pressure, CPU temperature, GPU temperature.
struct MetricRow: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme
    var valueSize: CGFloat = 15
    var spacing: CGFloat = 14
    /// Window only: show system power under CPU and GPU busy % under GPU temperature.
    var showsDetails = false

    var body: some View {
        let t = appState.t
        let pressureTint = Self.pressureTint(appState.memoryPressure.level, theme: theme)
        HStack(alignment: .top, spacing: spacing) {
            MetricReadout(theme: theme, label: t.cpu, value: "\(Int(appState.cpuUsage.rounded()))%",
                          ratio: appState.cpuUsage / 100, valueSize: valueSize,
                          detail: showsDetails ? appState.power.systemWatts.map(t.systemPower) : nil)
            MetricReadout(theme: theme, label: t.pressure, value: "\(Int(appState.memoryPressure.percent.rounded()))%",
                          ratio: appState.memoryPressure.percent / 100,
                          valueColor: pressureTint, tint: pressureTint ?? theme.accent, valueSize: valueSize)
            MetricReadout(theme: theme, label: t.temp, value: Self.celsius(appState.thermal.cpuAverageCelsius),
                          ratio: Self.heat(appState.thermal.cpuAverageCelsius), valueSize: valueSize)
            MetricReadout(theme: theme, label: t.gpu, value: Self.celsius(appState.thermal.gpuCelsius),
                          ratio: Self.heat(appState.thermal.gpuCelsius), valueSize: valueSize,
                          detail: showsDetails ? appState.gpuUsage.map { t.gpuUsage(Int($0.rounded())) } : nil)
        }
    }

    /// Normal pressure uses the regular ink/accent; warning and critical get a color.
    static func pressureTint(_ level: MemoryPressureLevel, theme: MmTheme) -> Color? {
        switch level {
        case .normal: return nil
        case .warning: return theme.amber
        case .critical: return theme.terracotta
        }
    }

    static func celsius(_ value: Double) -> String {
        value > 0 ? "\(Int(value.rounded()))°" : "--"
    }

    /// Maps 30...100 °C onto 0...1 so the meter turns terracotta around 90 °C.
    static func heat(_ value: Double) -> Double {
        (value - 30) / 70
    }
}

/// Current download and upload speed on one line, under the metric tiles.
struct NetworkRow: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        HStack(spacing: 12) {
            LetteringLabel(theme: theme, text: appState.t.network)
            Spacer(minLength: 0)
            rate("↓", appState.network?.download)
            rate("↑", appState.network?.upload)
        }
    }

    /// `ByteRateFormat.full` is always 8 characters, so the monospaced values never shift.
    private func rate(_ arrow: String, _ bytesPerSecond: Double?) -> some View {
        HStack(spacing: 3) {
            Text(arrow)
                .font(MmFont.hand(13, bold: true))
                .foregroundStyle(theme.accent)
            Text(ByteRateFormat.full(bytesPerSecond))
                .font(MmFont.mono(11.5, weight: .medium))
                .foregroundStyle(theme.ink)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// Fan header + slider (or unlock button / fanless note).
struct FanControlSection: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        let t = appState.t
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(theme: theme, text: t.fan)
                Spacer()
                if appState.hasFans {
                    Text(appState.fanReadout)
                        .font(MmFont.mono(11.5))
                        .foregroundStyle(theme.soft)
                }
            }

            if !appState.hasFans {
                Text(t.noFans)
                    .font(MmFont.hand(13))
                    .foregroundStyle(theme.soft)
            } else if !appState.isSMCAuthorized {
                Button(action: appState.authorize) {
                    Text(t.unlockFan)
                        .font(MmFont.hand(13, bold: true))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .sketchBorder(theme.ink, id: "unlock", fill: theme.surface)
                }
                .buttonStyle(.plain)
                Text(t.unlockHint)
                    .font(MmFont.hand(11.5))
                    .foregroundStyle(theme.soft)
            } else {
                fanModePicker(t: t)

                FanCurveChart(
                    theme: theme,
                    mode: appState.fanMode,
                    manualRatio: appState.fanSliderValue / 100,
                    current: appState.curveDot,
                    lift: appState.curveLift,
                    strings: t
                )
                .padding(.top, 2)

                switch appState.fanMode {
                case .auto:
                    Text(t.autoRule)
                        .font(MmFont.hand(12))
                        .foregroundStyle(theme.soft)
                case .cool, .chill:
                    if let rule = appState.activeCurveRule {
                        Text(rule)
                            .font(MmFont.hand(12))
                            .foregroundStyle(theme.soft)
                    }
                case .manual:
                    MmSlider(theme: theme, value: $appState.fanSliderValue, in: 0...100, step: 1) { editing in
                        appState.isDraggingFan = editing
                        if !editing {
                            appState.applyFanSlider(appState.fanSliderValue)
                        }
                    }
                    HStack {
                        Text(t.min)
                        Spacer()
                        Text(t.max)
                    }
                    .font(MmFont.hand(11.5))
                    .foregroundStyle(theme.soft)
                }
            }

            if let message = appState.statusText {
                Text(message)
                    .font(MmFont.hand(12))
                    .foregroundStyle(theme.terracotta)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func fanModePicker(t: Strings) -> some View {
        HStack(spacing: 7) {
            modeSegment(t.auto, mode: .auto)
            modeSegment(t.cool, mode: .cool)
            modeSegment(t.chill, mode: .chill)
            modeSegment(t.manual, mode: .manual)
        }
        .padding(.vertical, 3)
    }

    private func modeSegment(_ title: String, mode: FanControlMode) -> some View {
        let selected = appState.fanMode == mode
        return Button {
            appState.setFanMode(mode)
        } label: {
            Text(title)
                .font(MmFont.hand(13, bold: selected))
                .foregroundStyle(selected ? theme.ink : theme.soft)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .contentShape(Rectangle())
                .sketchBorder(selected ? theme.ink : theme.border, id: "mode." + mode.rawValue,
                              lineWidth: selected ? 1.1 : 0.8, fill: selected ? theme.selectionFill : nil)
                .overlay {
                    // The selected mode is circled in red pencil, as on a marked-up drawing.
                    if selected {
                        SketchEllipseShape(seed: Sketch.seed("circle." + mode.rawValue))
                            .stroke(theme.terracotta, style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                            .padding(.horizontal, -5)
                            .padding(.vertical, -6)
                            .allowsHitTesting(false)
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

/// A row of small choices drawn as one box; the chosen one is circled in red pencil.
struct SketchSegments<Value: Hashable>: View {
    let theme: MmTheme
    let id: String
    let options: [(title: String, value: Value)]
    let selected: Value?
    var segmentWidth: CGFloat = 24
    let onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                if index > 0 {
                    SketchLineShape(seed: Sketch.seed("\(id).sep\(index)"))
                        .stroke(theme.border, lineWidth: 0.7)
                        .frame(width: 12, height: 1)
                        .rotationEffect(.degrees(90))
                        .frame(width: 1, height: 12)
                }
                let isOn = option.value == selected
                Button {
                    onSelect(option.value)
                } label: {
                    Text(option.title)
                        .font(MmFont.mono(10.5, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? theme.ink : theme.soft)
                        .frame(width: segmentWidth, height: 18)
                        .contentShape(Rectangle())
                        .overlay {
                            if isOn {
                                SketchEllipseShape(seed: Sketch.seed("\(id).circle\(index)"))
                                    .stroke(theme.terracotta, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                                    .padding(.horizontal, 1)
                                    .padding(.vertical, -1)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 2)
        .sketchBorder(theme.border, id: id, lineWidth: 0.8)
    }
}

/// Two-segment EN | 中 switch.
struct LanguageToggle: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        SketchSegments(theme: theme, id: "language",
                       options: [("EN", AppLanguage.en), ("中", .zh)],
                       selected: appState.language, segmentWidth: 26) { appState.language = $0 }
    }
}

/// Three-segment menu bar preset switch (S / M / L). Circled only while the chosen items match a preset.
struct DensityToggle: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        let t = appState.t
        SketchSegments(theme: theme, id: "density",
                       options: [(t.densityCompact, MenuBarDensity.compact),
                                 (t.densityBalanced, .balanced),
                                 (t.densityFull, .full)],
                       selected: appState.menuBarPreset, segmentWidth: 22) { appState.applyMenuBarPreset($0) }
            .help(t.menuBarDensityHelp)
    }
}

/// Launch-at-login checkbox and Quit.
struct FooterBar: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        HStack(spacing: 8) {
            MmCheckbox(theme: theme, isChecked: appState.launchAtLogin) {
                appState.setLaunchAtLogin(!appState.launchAtLogin)
            }
            Text(appState.t.launchAtLogin)
                .font(MmFont.hand(13))
                .foregroundStyle(theme.ink)
            Spacer()
            Button(appState.t.quit) { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(MmFont.hand(13, bold: true))
                .foregroundStyle(theme.soft)
        }
    }
}
