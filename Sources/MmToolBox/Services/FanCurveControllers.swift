import Foundation

/// One sample of what the curve controllers look at. Temperatures in °C (0 = no reading).
struct FanControlInputs {
    var cpuAverage: Double
    /// Interior heat near the heatsink (`TH0x`), which leads the case by a minute or two.
    var interior: Double
    /// Hottest of palm rest / battery.
    var chassis: Double
    /// macOS thermal state is `serious` or worse.
    var isThrottling: Bool
    /// The app's emergency safety net has tripped: run at full speed until it clears.
    var isEmergency: Bool
    /// Seconds since the previous sample.
    var interval: TimeInterval
}

/// Piecewise-linear map, flat beyond the first and last points.
struct LinearCurve {
    let points: [(x: Double, y: Double)]

    func callAsFunction(_ x: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.x {
            return a.y + (b.y - a.y) * (x - a.x) / max(b.x - a.x, .ulpOfOne)
        }
        return last.y
    }
}

/// Exponential smoothing with a time constant, so behaviour doesn't depend on the sample rate.
private func smooth(_ previous: inout Double?, _ value: Double, tau: TimeInterval, dt: TimeInterval) -> Double {
    guard let prev = previous else {
        previous = value
        return value
    }
    let alpha = 1 - exp(-dt / tau)
    let next = prev + (value - prev) * alpha
    previous = next
    return next
}

/// Moves `output` toward `target`: rising at `risePerSecond`, falling at `fallPerSecond` only after
/// `holdBeforeFall` seconds without a rise (so a brief dip in load doesn't make the fan hunt).
private struct SlewLimiter {
    var output: Double = 0
    private var holdRemaining: TimeInterval = 0

    /// Keeps the current output for at least `seconds` more before it may start falling.
    mutating func hold(atLeast seconds: TimeInterval) {
        holdRemaining = max(holdRemaining, seconds)
    }

    /// Starts at `value` and holds it for `hold` seconds before it may fall.
    mutating func reset(to value: Double, hold: TimeInterval = 0) {
        output = min(max(value, 0), 1)
        holdRemaining = hold
    }

    mutating func step(
        toward target: Double,
        risePerSecond: Double,
        fallPerSecond: Double,
        holdBeforeFall: TimeInterval,
        dt: TimeInterval
    ) -> Double {
        if target > output + 1e-6 {
            output = min(target, output + risePerSecond * dt)
            holdRemaining = holdBeforeFall
        } else {
            holdRemaining = max(0, holdRemaining - dt)
            if target < output && holdRemaining == 0 {
                output = max(target, output - fallPerSecond * dt)
            }
        }
        return output
    }
}

/// One curve mode. The fan speed is `curve(smoothed CPU average) + lift`, and that curve is exactly what
/// the app draws, so the live dot sits on it (or above it by the lift, which the chart marks).
///
/// Each curve has two parts. Below `setpoint` it's a gentle slope. From `setpoint` it climbs harder and
/// harder, reaching full speed 10–14°C later. macOS's own Auto mode is the extreme version: near idle
/// until ~97°C, then a wall to full speed within a few degrees (measured on an M3 MacBook Pro 14, see
/// `autoReference`). Both modes start climbing earlier and more gently, so they're always more active
/// than Auto without its sudden jump. (A steeper wall wouldn't buy much: on the dev Mac full speed vs.
/// idle is worth only ~4–8°C of CPU temperature.)
struct FanModeProfile {
    /// Smoothed CPU average → fan ratio, flat at the ends. The climb starts at `setpoint`.
    let curve: LinearCurve
    /// Where the slope ends and the climb to full speed begins (drawn in terracotta from here).
    let setpoint: Double
    /// Palm rest / battery above this slowly adds speed (1°C over for one minute adds 1.5%).
    let chassisTarget: Double
    /// Smoothing of the CPU average while it rises. The chip jumps to ~95°C within seconds of any load
    /// and drops just as fast, so it shows "busy right now" more than built-up heat. A longer time here
    /// lets a short burst pass without spinning the fan up, while sustained load still gets there within
    /// two or three minutes (about how fast the heat builds anyway). Falling always uses `cpuSmoothing`.
    let cpuRiseSmoothing: TimeInterval
    /// The curve only counts a temperature once the CPU has stayed at or above it for this long: it
    /// reads the lowest CPU average of the last `sustainWindow` seconds. An app that pegs the CPU for a
    /// minute and quits never moves the fan; once the load has lasted this long the fan ramps up as
    /// usual (eased by `cpuRiseSmoothing`), and it starts coming down as soon as the load ends. 0 = off.
    let sustainWindow: TimeInterval
    /// Extra speed from interior heat (`TH0x`), which warms up before the case does. nil = off.
    let interiorLift: LinearCurve?
    /// Cap on the extra speed from the case and interior.
    let maxLift: Double
    let risePerSecond: Double
    let fallPerSecond: Double
    let holdBeforeFall: TimeInterval

    /// Cool: always spinning and quiet; from 90°C it climbs gradually to full speed at 104°C, where Auto
    /// would only just be jumping off idle. It ignores bursts of work shorter than 90 s altogether,
    /// then ramps up gently (sustained 95°C: ~23% after 2 min, ~40% after 3, ~57% after 5), and settles
    /// back quickly once the load ends.
    static let cool = FanModeProfile(
        curve: LinearCurve(points: [(60, 0), (85, 0.35), (90, 0.42), (95, 0.60), (100, 0.82), (104, 1.0)]),
        setpoint: 90,
        chassisTarget: 35,
        cpuRiseSmoothing: 60,
        sustainWindow: 90,
        interiorLift: nil,
        maxLift: 0.10,
        risePerSecond: 0.01,
        fallPerSecond: 0.01,
        holdBeforeFall: 15
    )

    /// Chill: a cool case first, noise second. ≥25%, a higher slope, climbs from 85°C to full speed at
    /// 100°C, and adds up to 30% as soon as the interior or the palm rest warms up. The slope tops out at
    /// 45% by 80°C (it was 55%, which sounded too loud in everyday use around 70°C).
    static let chill = FanModeProfile(
        curve: LinearCurve(points: [(50, 0.25), (80, 0.45), (85, 0.52), (90, 0.64), (95, 0.80), (100, 1.0)]),
        setpoint: 85,
        chassisTarget: 32,
        cpuRiseSmoothing: 20,
        sustainWindow: 0,
        interiorLift: LinearCurve(points: [(42, 0), (47, 0.20)]),
        maxLift: 0.30,
        risePerSecond: 0.02,
        fallPerSecond: 0.005,
        holdBeforeFall: 60
    )

    /// macOS Auto as measured on the dev Mac (M3 MacBook Pro 14) under a staged CPU load: fan stopped
    /// at light load, ~2500 rpm (≈4%) from the mid 60s right up to ~96°C, then a wall to near full
    /// speed. Drawn as a dashed reference; on other Macs it's only an approximation.
    static let autoReference = LinearCurve(points: [(58, 0), (62, 0.04), (96, 0.04), (102, 0.98)])

    static func forMode(_ mode: FanControlMode) -> FanModeProfile? {
        switch mode {
        case .cool: return .cool
        case .chill: return .chill
        case .auto, .manual: return nil
        }
    }
}

/// Runs one `FanModeProfile`: always drives the fans (never hands back to macOS), never stops them,
/// and changes speed gradually, apart from a quick move right after a mode switch.
///
/// When the app's emergency safety net trips (`isEmergency`), the fan goes straight to full speed and
/// stays there; once it clears, it holds for `emergencyExitHold` before easing down. If macOS starts
/// throttling anyway, the fan heads for full speed 4× faster than usual.
struct FanModeController {
    /// Smoothing of the CPU average the curve reads (while falling, and while rising unless the profile
    /// sets a slower `cpuRiseSmoothing`). The raw average jumps ±5°C from one sample to the next; at 8 s
    /// the fan followed that by several percent. 20 s keeps it steady.
    static let cpuSmoothing: TimeInterval = 20
    /// 1°C over the chassis target for one minute adds 1.5%.
    static let trimPerDegreeSecond = 0.00025
    static let emergencyExitHold: TimeInterval = 60
    /// Speed of the transition after a reset, both ways: 0 → 100% in 20 s.
    static let transitionPerSecond = 0.05

    let profile: FanModeProfile

    /// The CPU average the curve last read (°C, nil until the first sample), after `sustainWindow` and
    /// smoothing. The chart's dot uses it, so it stays put during a short burst.
    private(set) var smoothedCPU: Double?
    /// Extra speed from the case and interior, on top of the curve (0...`maxLift`).
    private(set) var lift = 0.0

    /// (time, CPU average) for the last `sustainWindow` seconds, on the controller's own clock.
    private var recentCPU: [(at: TimeInterval, celsius: Double)] = []
    private var clock: TimeInterval = 0
    private var interiorSmoothed: Double?
    private var trim = 0.0
    private var isTransitioning = false
    private var slew = SlewLimiter()

    init(profile: FanModeProfile) {
        self.profile = profile
    }

    /// Starts from the fan's current position and moves to this mode's target at `transitionPerSecond`,
    /// with no hold. A mode switch is a deliberate choice, so it shouldn't wait out the anti-hunting
    /// ramp (which took over two minutes to come down from 80%). Once it lands, the normal ramp takes over.
    mutating func reset(startingAt ratio: Double) {
        smoothedCPU = nil
        recentCPU.removeAll()
        interiorSmoothed = nil
        trim = 0
        lift = 0
        isTransitioning = true
        slew.reset(to: ratio)
    }

    /// Returns the fan ratio (0...1) to run at.
    mutating func step(_ input: FanControlInputs) -> Double {
        let dt = input.interval
        clock += dt
        var sustained = input.cpuAverage
        if sustained > 0 && profile.sustainWindow > 0 {
            recentCPU.append((clock, sustained))
            recentCPU.removeAll { $0.at < clock - profile.sustainWindow }
            sustained = recentCPU.map(\.celsius).min() ?? sustained
        }
        let rising = sustained > (smoothedCPU ?? 0)
        let cpu = sustained > 0
            ? smooth(&smoothedCPU, sustained,
                     tau: rising ? profile.cpuRiseSmoothing : Self.cpuSmoothing, dt: dt)
            : (smoothedCPU ?? 0)

        if input.chassis > 0 {
            trim += (input.chassis - profile.chassisTarget) * Self.trimPerDegreeSecond * dt
            trim = min(max(trim, 0), profile.maxLift)
        }
        var interiorPart = 0.0
        if let interiorLift = profile.interiorLift, input.interior > 0 {
            interiorPart = interiorLift(smooth(&interiorSmoothed, input.interior, tau: 20, dt: dt))
        }
        lift = min(max(trim, interiorPart), profile.maxLift)

        if input.isEmergency {
            isTransitioning = false
            slew.reset(to: 1, hold: Self.emergencyExitHold)
            return 1
        }
        let target = input.isThrottling ? 1.0 : min(profile.curve(cpu) + lift, 1.0)

        if isTransitioning {
            let output = slew.step(toward: target, risePerSecond: Self.transitionPerSecond,
                                   fallPerSecond: Self.transitionPerSecond, holdBeforeFall: 0, dt: dt)
            if abs(output - target) < 1e-6 {
                isTransitioning = false
                slew.hold(atLeast: profile.holdBeforeFall)
            }
            return output
        }
        return slew.step(
            toward: target,
            risePerSecond: profile.risePerSecond * (input.isThrottling ? 4 : 1),
            fallPerSecond: profile.fallPerSecond,
            holdBeforeFall: profile.holdBeforeFall,
            dt: dt
        )
    }
}
