import Foundation
import WarmCore

@main
enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--status") {
            let preferences = Settings().load()
            let reading = Sensors().read()
            var controller = Controller()
            let decision = controller.decide(reading, preferences, now: 0)
            let target = reading.onCharger ? preferences.target : preferences.batteryTarget
            print("palm rest  \(reading.palm.celsius)  (target \(Optional(target).celsius))")
            print("battery    \(reading.battery.celsius)  (limit \(Optional(Controller.batteryLimit).celsius))")
            print("chip       \(reading.chip.celsius)  (limit 90.0°C)")
            print("status     \(decision.text)")
        } else {
            KeepWarmApp.main()
        }
    }
}
