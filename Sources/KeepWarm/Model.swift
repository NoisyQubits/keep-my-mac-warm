import Foundation
import IOKit.ps
import Observation
import ServiceManagement
import WarmCore

struct Settings {
    private let defaults = UserDefaults(suiteName: "local.keepwarm.settings")!

    func load() -> Preferences {
        var p = Preferences()
        p.enabled = defaults.object(forKey: "enabled") as? Bool ?? p.enabled
        p.target = defaults.object(forKey: "target") as? Double ?? p.target
        p.heatsOnBattery = defaults.object(forKey: "heatsOnBattery") as? Bool ?? p.heatsOnBattery
        p.batteryTarget = defaults.object(forKey: "batteryTarget") as? Double ?? p.batteryTarget
        p.followsWeather = defaults.object(forKey: "followsWeather") as? Bool ?? p.followsWeather
        return p
    }

    func save(_ p: Preferences) {
        defaults.set(p.enabled, forKey: "enabled")
        defaults.set(p.target, forKey: "target")
        defaults.set(p.heatsOnBattery, forKey: "heatsOnBattery")
        defaults.set(p.batteryTarget, forKey: "batteryTarget")
        defaults.set(p.followsWeather, forKey: "followsWeather")
    }
}

@MainActor @Observable
final class Model {
    var preferences: Preferences { didSet { settings.save(preferences); tick() } }
    /// Preferences with the weather applied: what the controller actually uses.
    var active: Preferences { preferences.adjusted(outside: weather.outside) }
    let weather = Weather()
    var menuOpen = false { didSet { tick() } }
    private(set) var reading: Reading
    private(set) var decision: Decision = .paused(.off)
    private(set) var loginError: String?
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    @ObservationIgnored private let settings = Settings()
    @ObservationIgnored private let sensors = Sensors()
    @ObservationIgnored private let heater = Heater()
    @ObservationIgnored private var controller = Controller()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var activity: NSObjectProtocol?

    init() {
        preferences = settings.load()
        reading = sensors.read()
        watchPowerSource()
        weather.start { [weak self] in self?.tick() }
        tick()
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func tick() {
        if preferences.enabled, preferences.followsWeather { weather.refreshIfNeeded() }
        reading = sensors.read()
        decision = controller.decide(reading, active, now: ProcessInfo.processInfo.systemUptime)
        heater.set(duty: decision.duty)
        keepLoopOnTime(decision.duty > 0)
        schedule()
    }

    /// When heating on battery isn't allowed, the timer is removed entirely.
    /// The power source notification wakes the app when a charger is connected.
    private func schedule() {
        let needed = menuOpen || ![.paused(.off), .paused(.onBattery), .paused(.lowCharge)].contains(decision)
        if needed, timer == nil {
            let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !needed {
            timer?.invalidate()
            timer = nil
        }
    }

    /// Stops App Nap from delaying the control loop while heating. Does not keep the Mac awake.
    private func keepLoopOnTime(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Regulating temperature")
        } else if !on, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    private func watchPowerSource() {
        // The model lives as long as the app, so an unretained pointer is safe.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            let model = Unmanaged<Model>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { model.tick() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
}

extension Decision {
    var text: String {
        switch self {
        case .heat: "Warming up"
        case .atTarget: "At your target"
        case .paused(.off): "Off"
        case .paused(.onBattery): "Waiting for the charger"
        case .paused(.lowCharge): "Paused: battery at \(Controller.minimumCharge)% or less"
        case .paused(.lowPowerMode): "Paused: Low Power Mode is on"
        case .paused(.noSensors): "Can't read this Mac's temperature sensors"
        case .paused(.unattended): "Paused while the screen is off"
        case .paused(.busy): "Your own work is keeping it warm"
        case .paused(.chipHot): "Paused: the Mac is already working hard"
        case .paused(.batteryWarm): "Paused: battery is warm enough"
        case .paused(.weakCharger): "Paused: the charger can't keep up"
        }
    }
}

extension Double? {
    var celsius: String { map { String(format: "%.1f°C", $0) } ?? "–" }
}
