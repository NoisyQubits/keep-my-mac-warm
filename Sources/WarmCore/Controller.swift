import Foundation

public enum Decision: Equatable, Sendable {
    case heat(duty: Double)
    case atTarget
    case paused(Pause)

    public var duty: Double {
        if case .heat(let duty) = self { duty } else { 0 }
    }
}

public enum Pause: Equatable, Sendable {
    case off, onBattery, lowCharge, lowPowerMode, noSensors, unattended, busy, chipHot, batteryWarm, weakCharger
}

public struct Preferences: Equatable, Sendable {
    public var enabled = true
    /// Palm rest target on the charger, °C.
    public var target = 30.0
    public var heatsOnBattery = true
    /// Palm rest target on battery, °C.
    public var batteryTarget = 29.0
    /// Choose both targets from the outdoor temperature when it is known.
    public var followsWeather = true

    public init() {}

    public func adjusted(outside: Double?) -> Preferences {
        guard followsWeather, let outside else { return self }
        var result = self
        result.target = Self.comfortable(outside: outside)
        result.batteryTarget = min(result.target, Controller.batteryTargets.upperBound)
        return result
    }

    /// 33°C when it is 18°C or colder, falling to 28°C at 30°C, in half degrees.
    /// Hands are usually around 28 to 32°C in cool weather, and metal feels warm only above that.
    static func comfortable(outside: Double) -> Double {
        let target = 33 - (outside - 18) * 5 / 12
        return (min(max(target, 28), 33) * 2).rounded() / 2
    }
}

/// Decides how hard to heat. Pure logic: no clocks, sensors or threads.
public struct Controller: Sendable {
    public static let targets: ClosedRange<Double> = 28...34
    /// Narrower on battery, where every extra degree costs runtime.
    public static let batteryTargets: ClosedRange<Double> = 28...31
    /// On battery, heating stops at or below this charge percentage.
    public static let minimumCharge = 50
    /// Heating fades out as the battery nears this and is always off at or above it.
    public static let batteryLimit = 35.0

    /// Whole-Mac power to aim for at full heat, watts. The user's own work counts toward it.
    static let chargerWatts = 20.0
    static let batteryWatts = 12.0
    static let idleWatts = 6.0
    /// The same duty can produce very different power depending on which cores macOS picks,
    /// so duty is adjusted a little each step until measured power matches.
    static let maxDuty = 0.8
    static let startDuty = 0.05
    static let dutyPerWatt = 0.005
    /// Full power until this close to the target, then fade out.
    static let palmBand = 0.5
    static let batteryBand = 1.5
    /// Power fades out over this band, which settles the chip around 80°C.
    static let chipLimit = 90.0
    static let chipBand = 15.0
    static let drainMilliamps = -200
    /// macOS refreshes battery current slowly, so a drain has to last before it counts.
    static let drainPatience: TimeInterval = 90
    static let drainCooldown: TimeInterval = 600

    private var duty: Double?
    private var drainingSince: TimeInterval?
    private var blockedUntil: TimeInterval?

    public init() {}

    /// `now` is any steadily increasing time in seconds.
    public mutating func decide(_ reading: Reading, _ preferences: Preferences, now: TimeInterval) -> Decision {
        if !reading.onCharger {
            drainingSince = nil
            blockedUntil = nil
        }
        let decision = evaluate(reading, preferences, now: now)
        if decision.duty == 0 {
            drainingSince = nil
            if decision != .paused(.busy) { duty = nil }
        }
        return decision
    }

    private mutating func evaluate(_ reading: Reading, _ preferences: Preferences, now: TimeInterval) -> Decision {
        guard preferences.enabled else { return .paused(.off) }
        if !reading.onCharger {
            guard preferences.heatsOnBattery else { return .paused(.onBattery) }
            guard let charge = reading.charge, charge > Self.minimumCharge else { return .paused(.lowCharge) }
            guard !reading.lowPowerMode else { return .paused(.lowPowerMode) }
        }
        guard let palm = reading.palm, let battery = reading.battery, let chip = reading.chip, let watts = reading.watts else { return .paused(.noSensors) }
        guard !reading.unattended else { return .paused(.unattended) }
        guard battery < Self.batteryLimit else { return .paused(.batteryWarm) }
        guard !reading.hot, chip < Self.chipLimit else { return .paused(.chipHot) }

        if let until = blockedUntil {
            if now < until { return .paused(.weakCharger) }
            blockedUntil = nil
        }
        if reading.onCharger, reading.batteryMilliamps < Self.drainMilliamps {
            let since = drainingSince ?? now
            drainingSince = since
            if now - since >= Self.drainPatience {
                blockedUntil = now + Self.drainCooldown
                return .paused(.weakCharger)
            }
        } else {
            drainingSince = nil
        }

        let range = reading.onCharger ? Self.targets : Self.batteryTargets
        let wanted = reading.onCharger ? preferences.target : preferences.batteryTarget
        let target = min(max(wanted, range.lowerBound), range.upperBound)
        guard palm < target else { return .atTarget }
        let need = min((target - palm) / Self.palmBand, 1)
        let room = min((Self.batteryLimit - battery) / Self.batteryBand, 1)
        let strength = min(need, room, (Self.chipLimit - chip) / Self.chipBand)
        let fullWatts = reading.onCharger ? Self.chargerWatts : Self.batteryWatts
        let wantedWatts = Self.idleWatts + (fullWatts - Self.idleWatts) * strength
        let adjusted = duty.map { $0 + (wantedWatts - watts) * Self.dutyPerWatt } ?? Self.startDuty
        let next = min(max(adjusted, 0), Self.maxDuty * strength)
        duty = next
        return next > 0.01 ? .heat(duty: next) : .paused(.busy)
    }
}
