import Testing
@testable import WarmCore

private func reading(palm: Double? = 27, battery: Double? = 29, chip: Double? = 60, watts: Double? = 6, onCharger: Bool = true, charge: Int? = 100, lowPower: Bool = false, milliamps: Int = 0,
                     unattended: Bool = false, hot: Bool = false) -> Reading {
    Reading(palm: palm, battery: battery, chip: chip, watts: watts, onCharger: onCharger, charge: charge, lowPowerMode: lowPower, batteryMilliamps: milliamps, unattended: unattended, hot: hot)
}

private func prefs(_ target: Double = 30, enabled: Bool = true, onBattery: Bool = true) -> Preferences {
    var preferences = Preferences()
    preferences.enabled = enabled
    preferences.target = target
    preferences.batteryTarget = target
    preferences.heatsOnBattery = onBattery
    return preferences
}

private func decide(_ reading: Reading, target: Double = 30, enabled: Bool = true, onBattery: Bool = true) -> Decision {
    var controller = Controller()
    return controller.decide(reading, prefs(target, enabled: enabled, onBattery: onBattery), now: 0)
}

@Test func heatsWhenColdOnCharger() {
    #expect(decide(reading()) == .heat(duty: Controller.startDuty))
}

@Test func neverHeatsWhenItShouldNot() {
    #expect(decide(reading(onCharger: false), onBattery: false) == .paused(.onBattery))
    #expect(decide(reading(), enabled: false) == .paused(.off))
    #expect(decide(reading(palm: nil)) == .paused(.noSensors))
    #expect(decide(reading(battery: nil)) == .paused(.noSensors))
    #expect(decide(reading(watts: nil)) == .paused(.noSensors))
    #expect(decide(reading(chip: nil)) == .paused(.noSensors))
    #expect(decide(reading(chip: 90)) == .paused(.chipHot))
    #expect(decide(reading(unattended: true)) == .paused(.unattended))
    #expect(decide(reading(hot: true)) == .paused(.chipHot))
    #expect(decide(reading(battery: 35)) == .paused(.batteryWarm))
    #expect(decide(reading(palm: 30)) == .atTarget)
}

@Test func batteryModeIsGentlerAndStopsAtMinimumCharge() {
    // A normal discharge current must not trip the weak charger check.
    var controller = Controller()
    for now in stride(from: 0.0, to: 600, by: 5) {
        #expect(controller.decide(reading(onCharger: false, milliamps: -900), prefs(), now: now).duty > 0)
    }
    #expect(decide(reading(palm: 31, onCharger: false), target: 34) == .atTarget)
    #expect(decide(reading(onCharger: false, charge: 51)).duty > 0)
    #expect(decide(reading(onCharger: false, charge: 50)) == .paused(.lowCharge))
    #expect(decide(reading(onCharger: false, charge: nil)) == .paused(.lowCharge))
    #expect(decide(reading(onCharger: false, lowPower: true)) == .paused(.lowPowerMode))
    #expect(decide(reading(battery: 35, onCharger: false)) == .paused(.batteryWarm))
    #expect(decide(reading(charge: 10, lowPower: true)).duty > 0)
}

@Test func fadesNearTargetAndNearBatteryLimit() {
    #expect(decide(reading(palm: 29.95)).duty <= Controller.maxDuty * 0.11)
    #expect(decide(reading(battery: 34.9), target: 34).duty <= Controller.maxDuty * 0.07)
}

@Test func outOfRangeTargetIsClamped() {
    #expect(decide(reading(palm: 34, battery: 34), target: 90) == .atTarget)
}

@Test func lastingDrainPausesThenRetries() {
    var controller = Controller()
    let draining = reading(milliamps: -900)
    #expect(controller.decide(draining, prefs(30), now: 0).duty > 0)
    #expect(controller.decide(draining, prefs(30), now: 60).duty > 0)
    #expect(controller.decide(draining, prefs(30), now: 90) == .paused(.weakCharger))
    #expect(controller.decide(reading(), prefs(30), now: 600) == .paused(.weakCharger))
    #expect(controller.decide(reading(), prefs(30), now: 690).duty > 0)
}

@Test func briefDrainIsIgnored() {
    var controller = Controller()
    _ = controller.decide(reading(milliamps: -900), prefs(30), now: 0)
    _ = controller.decide(reading(), prefs(30), now: 60)
    #expect(controller.decide(reading(milliamps: -900), prefs(30), now: 120).duty > 0)
}

@Test func backsOffWhileTheUserIsBusy() {
    var controller = Controller()
    var decision = Decision.atTarget
    for step in 0..<20 { decision = controller.decide(reading(watts: 40), prefs(), now: Double(step) * 5) }
    #expect(decision == .paused(.busy))
    for step in 20..<40 { decision = controller.decide(reading(watts: 6), prefs(), now: Double(step) * 5) }
    #expect(decision.duty > 0)
}

@Test func weatherSetsTargets() {
    let set = prefs(30)
    #expect(set.adjusted(outside: 5).target == 33)
    #expect(set.adjusted(outside: 18).target == 33)
    #expect(set.adjusted(outside: 18).batteryTarget == 31)
    #expect(set.adjusted(outside: 24).target == 30.5)
    #expect(set.adjusted(outside: 40).target == 28)
    #expect(set.adjusted(outside: nil) == set)
    var manual = set
    manual.followsWeather = false
    #expect(manual.adjusted(outside: 5) == manual)
}

/// Four hours on a rough thermal model fitted to a MacBook Air M5, 6 W idle. `gain` is the watts
/// produced per unit of duty, which varies with the cores macOS picks.
@Test(arguments: [18.0, 25.0, 30.0], [15.0, 42.0, 100.0])
func simulatedMacStaysSafeAndSettles(ambient: Double, gain: Double) {
    for (onCharger, targets) in [(true, Controller.targets), (false, Controller.batteryTargets)] {
        for target in stride(from: targets.lowerBound, through: targets.upperBound, by: 1) {
            let fullWatts = onCharger ? Controller.chargerWatts : Controller.batteryWatts
            var controller = Controller()
            var battery = ambient + 3.5, palm = ambient + 2.5, watts = 6.0
            var peakBattery = battery, peakWatts = 0.0, peakChip = 0.0, duty = 0.0
            for step in 0..<2880 {
                let chip = ambient + 15 + 2.6 * watts
                peakChip = max(peakChip, chip)
                let now = reading(palm: palm, battery: battery, chip: chip, watts: watts, onCharger: onCharger)
                duty = controller.decide(now, prefs(target), now: Double(step) * 5).duty
                watts = 6 + gain * duty
                battery += (watts - 1.7 * (battery - ambient)) / 1300 * 5
                palm += (ambient + 0.7 * (battery - ambient) - palm) / 60 * 5
                peakBattery = max(peakBattery, battery)
                if step > 0 { peakWatts = max(peakWatts, watts) }
                #expect(palm <= max(target, ambient + 2.6) + 0.3)
            }
            #expect(peakBattery <= max(Controller.batteryLimit, ambient + 3.6))
            #expect(peakWatts <= fullWatts + 1)
            #expect(peakChip < Controller.chipLimit)
            let limited = battery > Controller.batteryLimit - Controller.batteryBand
                || watts > fullWatts - 0.5 || duty > Controller.maxDuty * 0.95
                || peakChip > Controller.chipLimit - Controller.chipBand
            #expect(limited || palm > target - 0.5)
        }
    }
}
