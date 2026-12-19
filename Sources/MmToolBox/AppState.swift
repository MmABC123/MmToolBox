import Foundation
import SwiftUI
import AppKit
import ServiceManagement
#if canImport(SMCKit)
import SMCKit
#endif

/// Something the popover/window should tell the user. Stored as data so it re-renders in the current language.
public enum StatusMessage: Equatable, Sendable {
    case fan(FanCommandError)
    /// Manual mode is running the fans at full speed until the Mac cools down, then back to its level.
    case emergencyManual(celsius: Int)
    /// A curve mode is running the fans at full speed until the Mac cools down.
    case emergencyFullSpeed(celsius: Int)
    case batteryAutoFan
    /// A curve mode is still selected but paused until power is plugged back in.
    case batteryPaused
    case launchAtLoginFailed(String)
}

@MainActor
public final class AppState: ObservableObject {
    public static let shared = AppState()

    /// Set before `shared` is first touched when rendering README screenshots (`--snapshot`): the app then
    /// never writes to the fans and never saves preferences, so it can run beside the real instance.
    public static var isSnapshotMode = false

    /// Once the hottest CPU sensor stays at or above this, every mode the app drives runs the fans at full
    /// speed (manual included: handing back to macOS would slow them, since Auto idles until ~97°C). macOS itself lets the CPU average sit near 97°C with peaks of
    /// 106–110°C before its fans speed up (measured on an M3 MacBook Pro 14), so a lower threshold would
    /// trip during ordinary heavy work; the curve modes' own climbs (from 85/90°C) do the everyday work.
    public static let emergencyCelsius: Double = 105
    /// Consecutive samples (~30 s) at or above `emergencyCelsius` before acting. The hotspot sensor
    /// (`TCMz`) runs 15°C+ above the others and touches 105°C during a heavy app's burst of work; at
    /// ~10 s that could send the fan to full speed (plus a minute's hold) for loads that ended soon after.
    /// macOS throttles the chip itself if it really overheats, so waiting longer here is safe.
    public static let emergencySampleThreshold = 15
    /// A mode at emergency full speed goes back to its curve or manual level once the hottest sensor
    /// drops below this.
    public static let emergencyResumeCelsius: Double = 95
    public static let sampleInterval: TimeInterval = 2
    /// GPU sensors can briefly report a placeholder while the GPU idles; keep showing the last real
    /// reading for this long before falling back to "--".
    public static let gpuReadingHold: TimeInterval = 10
    /// 5 minutes of samples for the window's history chart.
    public static let historyCapacity = 150

    private enum DefaultsKey {
        static let language = "language"
        static let windowPinned = "windowPinned"
        /// Pre-customization S / M / L setting; read once to seed `menuBarItems`.
        static let menuBarDensity = "menuBarDensity"
        static let menuBarItems = "menuBarItems"
        static let preferredCurveMode = "preferredCurveMode"
        static let migratedFromOldNames = "migratedFromOldNames"
    }

    /// The app was called CoolCurve, then Fanline, before it became MmToolBox. Carries the saved settings
    /// of those bundle ids over once (newest name first); anything already set under the new name wins.
    private static func migrateFromOldNames(_ defaults: UserDefaults) {
        guard !defaults.bool(forKey: DefaultsKey.migratedFromOldNames) else { return }
        for domain in ["com.fiveamai.Fanline", "com.fiveamai.CoolCurve"] {
            guard let old = defaults.persistentDomain(forName: domain) else { continue }
            for (key, value) in old where key != "migratedFromCoolCurve" && defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: DefaultsKey.migratedFromOldNames)
    }

    // MARK: Telemetry

    @Published public private(set) var cpuUsage: Double = 0
    @Published public private(set) var memoryPressure = MemoryPressure(percent: 0, level: .normal)
    @Published public private(set) var thermal = ThermalSnapshot(
        cpuAverageCelsius: 0, cpuPeakCelsius: 0, gpuCelsius: 0, palmRestCelsius: 0, fans: [], hasFtstKey: false
    )
    @Published public private(set) var thermalLevel: ThermalLevel = .nominal
    @Published public private(set) var gpuUsage: Double?
    @Published public private(set) var power = PowerStatus()
    /// Download / upload bytes per second; nil until two samples have been taken.
    @Published public private(set) var network: NetworkSpeed?
    @Published public private(set) var topProcesses: [HeatSource] = []
    @Published public var isHeatSourceExpanded = false
    @Published public private(set) var tempHistory: [Double] = []
    @Published public private(set) var fanHistory: [Double] = []
    @Published public private(set) var thermalHistory: [ThermalLevel] = []

    // MARK: Preferences

    @Published public var language: AppLanguage {
        didSet { if !Self.isSnapshotMode { UserDefaults.standard.set(language.rawValue, forKey: DefaultsKey.language) } }
    }
    @Published public var isWindowPinned: Bool {
        didSet { if !Self.isSnapshotMode { UserDefaults.standard.set(isWindowPinned, forKey: DefaultsKey.windowPinned) } }
    }
    @Published public var menuBarItems: Set<MenuBarItem> {
        didSet {
            guard !Self.isSnapshotMode else { return }
            UserDefaults.standard.set(MenuBarItem.allCases.filter(menuBarItems.contains).map(\.rawValue),
                                      forKey: DefaultsKey.menuBarItems)
        }
    }

    @Published public private(set) var launchAtLogin = false

    // MARK: Fan control

    @Published public private(set) var fanMode: FanControlMode = .auto {
        didSet { syncFanSlider() }
    }
    /// Manual fan level, 0...100 (% of the way from min to max RPM).
    @Published public private(set) var manualFanLevel: Double = 50 {
        didSet { syncFanSlider() }
    }
    /// Manual slider position shared by popover and window (0 = min RPM, 100 = max RPM).
    /// (Lives here because `@State` doesn't compile with the Command Line Tools toolchain.)
    @Published public var fanSliderValue: Double = 50
    @Published public var isDraggingFan = false
    @Published public private(set) var isSMCAuthorized = false
    @Published public private(set) var status: StatusMessage?

    public let fanService = FanControlService()
    private let monitor = SystemMonitorService()
    private let processSampler = ProcessSampler()
    private let networkMonitor = NetworkMonitorService()
    private var timer: Timer?
    private var wasOnAC: Bool?
    private var coolController = FanModeController(profile: .cool)
    private var chillController = FanModeController(profile: .chill)
    /// Set when a curve mode starts or resumes, so its controller restarts from the fan's current speed.
    private var curveNeedsReset = true
    private var isSmartEngaged = false
    /// Last curve speed written, and last computed, in whole percent.
    private var lastSmartWrittenPercent: Int?
    private var lastSmartOutputPercent: Int?
    private var hotSampleCount = 0
    private var lastGPUReading: (celsius: Double, at: Date)?
    private var isSamplingProcesses = false
    private var isCurveEmergency = false
    /// Manual mode is at emergency full speed; `manualFanLevel` keeps the level to return to.
    private var isManualEmergency = false

    private init() {
        let defaults = UserDefaults.standard
        if !Self.isSnapshotMode { Self.migrateFromOldNames(defaults) }
        language = defaults.string(forKey: DefaultsKey.language).flatMap(AppLanguage.init) ?? .systemDefault
        isWindowPinned = defaults.bool(forKey: DefaultsKey.windowPinned)
        if let saved = defaults.stringArray(forKey: DefaultsKey.menuBarItems) {
            menuBarItems = Set(saved.compactMap(MenuBarItem.init))
        } else {
            let density = defaults.string(forKey: DefaultsKey.menuBarDensity).flatMap(MenuBarDensity.init) ?? .full
            menuBarItems = density.items
        }
        isSMCAuthorized = fanService.isHelperAuthorized()
        launchAtLogin = SMAppService.mainApp.status == .enabled

        refresh()
        if !Self.isSnapshotMode { adoptCurrentFanState() }
        if !Self.isSnapshotMode, fanMode == .auto,
           let savedRaw = defaults.string(forKey: DefaultsKey.preferredCurveMode),
           let savedMode = FanControlMode(storedValue: savedRaw),
           savedMode.isCurveMode,
           isSMCAuthorized && hasFans {
            enableCurveMode(savedMode)
        }

        timer = Timer.scheduledTimer(withTimeInterval: Self.sampleInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    // MARK: - Derived values

    public var t: Strings { language.strings }

    public var hasFans: Bool { !thermal.fans.isEmpty }

    public var averageFanRPM: Int {
        guard hasFans else { return 0 }
        return Int(thermal.fans.map(\.currentRPM).reduce(0, +) / Double(thermal.fans.count))
    }

    public var maxFanRPM: Double { thermal.fans.map(\.maxRPM).max() ?? 0 }

    /// The busiest process, but only while the Mac is actually working or warm — otherwise nil, and the row hides.
    public var heatSource: HeatSource? {
        guard let top = topProcesses.first, top.cpuPercent >= 30 else { return nil }
        let isBusyOrWarm = cpuUsage >= 40 || thermal.cpuAverageCelsius >= 75 || thermalLevel >= .fair
        return isBusyOrWarm ? top : nil
    }

    /// Text for the thermal badge; nil while macOS reports a nominal thermal state.
    public var thermalBadge: String? {
        switch thermalLevel {
        case .nominal: return nil
        case .fair: return t.thermalFair
        case .serious: return t.thermalSerious
        case .critical: return t.thermalCritical
        }
    }

    /// The menu bar text for the chosen items, from the latest readings.
    public var menuBarText: NSAttributedString {
        MenuBarFormat.attributedText(menuBarItems, MenuBarValues(
            cpu: Int(cpuUsage.rounded()),
            memory: Int(memoryPressure.percent.rounded()),
            cpuTemp: thermal.cpuAverageCelsius > 0 ? Int(thermal.cpuAverageCelsius.rounded()) : nil,
            gpuTemp: thermal.gpuCelsius > 0 ? Int(thermal.gpuCelsius.rounded()) : nil,
            fanRPM: hasFans ? averageFanRPM : nil,
            watts: power.systemWatts.map { Int($0.rounded()) },
            download: network?.download,
            upload: network?.upload,
            mode: fanModeName
        ))
    }

    /// Fixed width of the status item for the current items and language.
    public var menuBarWidth: CGFloat {
        MenuBarFormat.statusItemWidth(menuBarItems, modeNames: [t.auto, t.cool, t.chill, t.manual])
    }

    /// The S / M / L preset matching the current items, if any.
    public var menuBarPreset: MenuBarDensity? {
        MenuBarDensity.allCases.first { $0.items == menuBarItems }
    }

    public func applyMenuBarPreset(_ preset: MenuBarDensity) {
        menuBarItems = preset.items
    }

    public func toggleMenuBarItem(_ item: MenuBarItem) {
        if menuBarItems.contains(item) {
            menuBarItems.remove(item)
        } else {
            menuBarItems.insert(item)
        }
    }

    private var fanModeName: String {
        switch fanMode {
        case .auto: return t.auto
        case .cool: return t.cool
        case .chill: return t.chill
        case .manual: return t.manual
        }
    }

    public var statusText: String? {
        guard let status else { return nil }
        switch status {
        case .fan(.notAuthorized): return t.errNotAuthorized
        case .fan(.helperMissing): return t.errHelperMissing
        case .fan(.authorizationFailed(let detail)): return t.errAuthorization(detail)
        case .fan(.commandFailed(let detail)): return t.errCommand(detail)
        case .emergencyManual(let celsius): return t.emergencyManual(celsius, Int(Self.emergencyResumeCelsius))
        case .emergencyFullSpeed(let celsius): return t.emergencyFullSpeed(celsius, Int(Self.emergencyResumeCelsius))
        case .batteryAutoFan: return t.batteryAutoFan
        case .batteryPaused: return t.batteryPaused
        case .launchAtLoginFailed(let detail): return t.launchAtLoginFailed(detail)
        }
    }

    public var fanReadout: String {
        if isDraggingFan {
            return targetRPM(forLevel: fanSliderValue).map(t.targetRPM) ?? ""
        }
        let mode: String
        switch fanMode {
        case .auto: mode = t.auto
        case .cool: mode = t.cool
        case .chill: mode = t.chill
        case .manual: mode = t.manual
        }
        return averageFanRPM > 0 ? "\(mode) · \(averageFanRPM) rpm" : "\(mode) · \(t.stopped)"
    }

    public var activeCurveRule: String? {
        switch fanMode {
        case .cool: return t.coolRule
        case .chill: return t.chillRule
        case .auto, .manual: return nil
        }
    }

    /// Current CPU °C and fan position (0 = min RPM, 1 = max) for the dot on the curve chart.
    /// The chart's live dot: the CPU average the active curve reads (smoothed, so it matches the curve)
    /// and where the fan really is.
    public var curveDot: (celsius: Double, ratio: Double)? {
        guard hasFans, thermal.cpuAverageCelsius > 0 else { return nil }
        let smoothed = isSmartEngaged ? activeController?.smoothedCPU : nil
        return (smoothed ?? thermal.cpuAverageCelsius, currentFanRatio)
    }

    /// Extra speed the active curve mode adds for the case and interior, on top of its curve.
    public var curveLift: Double {
        guard isSmartEngaged else { return 0 }
        return activeController?.lift ?? 0
    }

    private var activeController: FanModeController? {
        switch fanMode {
        case .cool: return coolController
        case .chill: return chillController
        case .auto, .manual: return nil
        }
    }

    /// Approximate RPM of the first fan at a given manual level.
    public func targetRPM(forLevel level: Double) -> Int? {
        guard let fan = thermal.fans.first else { return nil }
        return Int(fan.minRPM + (fan.maxRPM - fan.minRPM) * level / 100)
    }

    // MARK: - Telemetry

    public func refresh() {
        cpuUsage = monitor.sampleCPU()
        memoryPressure = monitor.sampleMemoryPressure()
        thermal = holdingGPUReading(fanService.readSnapshot())
        thermalLevel = monitor.sampleThermalLevel()
        gpuUsage = monitor.sampleGPUUsage()
        power = monitor.samplePowerStatus { [fanService] in fanService.readSystemPowerWatts() }
        network = networkMonitor.sample()
        // Walking every process is only worth it while the heat-source row could show (see `heatSource`).
        let wantsProcesses = isHeatSourceExpanded || cpuUsage >= 40
            || thermal.cpuAverageCelsius >= 75 || thermalLevel >= .fair
        if wantsProcesses {
            topProcesses = processSampler.sampleTopProcesses(limit: 3)
        } else if isSamplingProcesses {
            topProcesses = []
            processSampler.reset()
        }
        isSamplingProcesses = wantsProcesses
        if heatSource == nil && isHeatSourceExpanded {
            isHeatSourceExpanded = false
        }

        append(thermal.cpuAverageCelsius, to: &tempHistory)
        append(Double(averageFanRPM), to: &fanHistory)
        append(thermalLevel, to: &thermalHistory)

        // Unplugging ends a manual fixed speed so it can't drain the battery. Curve modes stay selected
        // and pause themselves while on battery (see `updateCurveFan`).
        if let previousAC = wasOnAC, previousAC && !power.isOnAC && fanMode == .manual {
            restoreAuto(clearPreference: false)
            status = .batteryAutoFan
        }
        wasOnAC = power.isOnAC

        let hottest = max(thermal.cpuPeakCelsius, thermal.cpuHotspotCelsius)
        hotSampleCount = hottest >= Self.emergencyCelsius ? hotSampleCount + 1 : 0
        if hotSampleCount >= Self.emergencySampleThreshold {
            let celsius = Int(hottest.rounded())
            if fanMode == .manual && !isManualEmergency {
                isManualEmergency = true
                status = .emergencyManual(celsius: celsius)
                runFanCommand { $0.setAllFansRatio(1) }
            } else if fanMode.isCurveMode && !isCurveEmergency {
                isCurveEmergency = true
                status = .emergencyFullSpeed(celsius: celsius)
            }
        }

        if isManualEmergency && hottest < Self.emergencyResumeCelsius {
            isManualEmergency = false
            if case .emergencyManual = status { status = nil }
            if fanMode == .manual {
                let ratio = manualFanLevel / 100
                runFanCommand { $0.setAllFansRatio(ratio) }
            }
        }

        if fanMode.isCurveMode {
            updateCurveFan()
        }
    }

    /// Fills a missing GPU temperature with the last real one if it's recent enough.
    private func holdingGPUReading(_ snapshot: ThermalSnapshot) -> ThermalSnapshot {
        let now = Date()
        if snapshot.gpuCelsius > 0 {
            lastGPUReading = (snapshot.gpuCelsius, now)
            return snapshot
        }
        guard let last = lastGPUReading, now.timeIntervalSince(last.at) <= Self.gpuReadingHold else {
            return snapshot
        }
        return ThermalSnapshot(
            cpuAverageCelsius: snapshot.cpuAverageCelsius,
            cpuPeakCelsius: snapshot.cpuPeakCelsius,
            cpuHotspotCelsius: snapshot.cpuHotspotCelsius,
            gpuCelsius: last.celsius,
            palmRestCelsius: snapshot.palmRestCelsius,
            chassisCelsius: snapshot.chassisCelsius,
            internalCelsius: snapshot.internalCelsius,
            fans: snapshot.fans,
            hasFtstKey: snapshot.hasFtstKey
        )
    }

    private func append<Value>(_ value: Value, to history: inout [Value]) {
        history.append(value)
        if history.count > Self.historyCapacity {
            history.removeFirst(history.count - Self.historyCapacity)
        }
    }

    /// If fans were already in manual mode when we launched, reflect that in the UI.
    private func adoptCurrentFanState() {
        guard let fan = thermal.fans.first(where: \.isManualMode), fan.maxRPM > fan.minRPM else { return }
        fanMode = .manual
        manualFanLevel = min(max((fan.targetRPM - fan.minRPM) / (fan.maxRPM - fan.minRPM) * 100, 0), 100)
    }

    // MARK: - Fan Control

    private func syncFanSlider() {
        guard !isDraggingFan else { return }
        fanSliderValue = manualFanLevel
    }

    /// Manual slider value: 0 = min RPM, 100 = max RPM.
    public func applyFanSlider(_ value: Double) {
        setManualLevel(value)
    }

    public func setFanMode(_ mode: FanControlMode) {
        switch mode {
        case .auto:
            restoreAuto(clearPreference: true)
        case .cool, .chill:
            enableCurveMode(mode)
        case .manual:
            setManualLevel(manualFanLevel)
        }
    }

    public func restoreAuto(clearPreference: Bool = true) {
        if clearPreference {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.preferredCurveMode)
        }
        fanMode = .auto
        isSmartEngaged = false
        isCurveEmergency = false
        isManualEmergency = false
        lastSmartWrittenPercent = nil
        status = nil
        runFanCommand { $0.restoreAutomaticMode() }
    }

    public func enableCurveMode(_ mode: FanControlMode) {
        guard mode.isCurveMode, hasFans else { return }
        guard isSMCAuthorized else {
            status = .fan(.notAuthorized)
            return
        }
        let wasActivelyControlled = fanMode == .manual || isSmartEngaged
        UserDefaults.standard.set(mode.rawValue, forKey: DefaultsKey.preferredCurveMode)
        fanMode = mode
        isManualEmergency = false
        curveNeedsReset = true
        isSmartEngaged = false
        lastSmartWrittenPercent = nil
        status = nil
        updateCurveFan(forceReleaseWhenPaused: wasActivelyControlled)
    }

    public func setManualLevel(_ level: Double) {
        guard hasFans else { return }
        guard isSMCAuthorized else {
            status = .fan(.notAuthorized)
            return
        }
        UserDefaults.standard.removeObject(forKey: DefaultsKey.preferredCurveMode)
        fanMode = .manual
        isSmartEngaged = false
        isCurveEmergency = false
        lastSmartWrittenPercent = nil
        manualFanLevel = min(max(level, 0), 100)
        // Still too hot: remember the new level but keep full speed until the Mac cools down.
        if isManualEmergency { return }
        status = nil
        let ratio = manualFanLevel / 100
        runFanCommand { $0.setAllFansRatio(ratio) }
    }

    /// Runs one step of the active curve mode (`cool` or `chill`, both FanModeController).
    private func updateCurveFan(forceReleaseWhenPaused: Bool = false) {
        guard hasFans, isSMCAuthorized, fanMode.isCurveMode else { return }

        let hottest = max(thermal.cpuPeakCelsius, thermal.cpuHotspotCelsius)
        if isCurveEmergency && hottest < Self.emergencyResumeCelsius {
            isCurveEmergency = false
            if case .emergencyFullSpeed = status { status = nil }
        }

        // On battery: stay in this mode but let macOS drive the fans until power is back.
        if !power.isOnAC {
            status = .batteryPaused
            curveNeedsReset = true
            releaseCurve(force: forceReleaseWhenPaused)
            return
        }
        if status == .batteryPaused { status = nil }
        if isCurveEmergency {
            if case .emergencyFullSpeed = status {} else {
                status = .emergencyFullSpeed(celsius: Int(hottest.rounded()))
            }
        }

        if curveNeedsReset {
            curveNeedsReset = false
            let start = currentFanRatio
            coolController.reset(startingAt: start)
            chillController.reset(startingAt: start)
        }

        let inputs = FanControlInputs(
            cpuAverage: thermal.cpuAverageCelsius,
            interior: thermal.internalCelsius,
            chassis: thermal.chassisCelsius,
            isThrottling: thermalLevel >= .serious,
            isEmergency: isCurveEmergency,
            interval: Self.sampleInterval
        )
        let ratio: Double
        switch fanMode {
        case .cool: ratio = coolController.step(inputs)
        case .chill: ratio = chillController.step(inputs)
        case .auto, .manual: return
        }
        isSmartEngaged = true

        // Skip SMC writes for tiny moves while ramping, but always land on the value once it settles.
        let percent = Int((ratio * 100).rounded())
        let minStep = 2
        let settled = percent == lastSmartOutputPercent
        lastSmartOutputPercent = percent
        if let last = lastSmartWrittenPercent, abs(percent - last) < minStep && !(settled && percent != last) {
            return
        }
        lastSmartWrittenPercent = percent
        runFanCommand { $0.setAllFansRatio(Double(percent) / 100) }
    }

    /// Where the first fan sits between min (0) and max (1) RPM right now; 0 when stopped.
    var currentFanRatio: Double {
        guard let fan = thermal.fans.first, fan.maxRPM > fan.minRPM else { return 0 }
        return min(max((fan.currentRPM - fan.minRPM) / (fan.maxRPM - fan.minRPM), 0), 1)
    }

    /// Hands the fans back to macOS while staying in the curve mode. Writes only if we were driving them
    /// (or `force`, when switching in from manual/another curve that may have left them pinned).
    private func releaseCurve(force: Bool) {
        let wasEngaged = isSmartEngaged
        isSmartEngaged = false
        lastSmartWrittenPercent = nil
        lastSmartOutputPercent = nil
        if wasEngaged || force {
            runFanCommand { $0.restoreAutomaticMode() }
        }
    }

    /// Snapshot mode only: show `mode` in the UI without driving the fans.
    func showModeForSnapshot(_ mode: FanControlMode) {
        guard Self.isSnapshotMode else { return }
        fanMode = mode
    }

    public func authorize() {
        let result = fanService.authorizePrivilegedHelper()
        isSMCAuthorized = fanService.isHelperAuthorized()
        if case .failure(let error) = result {
            status = .fan(error)
        } else {
            status = nil
        }
    }

    /// SMC writes can block for ~1s on M3/M4 (Ftst unlock), so they run off the main thread, one at a time
    /// in issue order (see `FanControlService.submit`).
    private func runFanCommand(_ work: @escaping @Sendable (FanControlService) -> FanCommandResult) {
        guard !Self.isSnapshotMode else { return }
        fanService.submit(work) { [weak self] result in
            // nil: a newer command superseded this one before it ran.
            guard case .failure(let error)? = result else { return }
            Task { @MainActor in self?.status = .fan(error) }
        }
    }

    // MARK: - Heat Source Actions

    public func activateProcess(_ source: HeatSource) {
        guard let app = NSRunningApplication(processIdentifier: source.id) else { return }
        app.activate()
    }

    public func terminateProcess(_ source: HeatSource, force: Bool) {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        guard source.id > 1 && source.id != selfPID else { return }
        if let app = NSRunningApplication(processIdentifier: source.id) {
            if force {
                _ = app.forceTerminate()
            } else {
                _ = app.terminate()
            }
        } else {
            _ = kill(source.id, force ? SIGKILL : SIGTERM)
        }
        topProcesses.removeAll { $0.id == source.id }
    }

    // MARK: - Launch at Login

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            status = nil
        } catch {
            status = .launchAtLoginFailed(error.localizedDescription)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
