import CoreGraphics
import Foundation
import IOKit
import IOKit.ps

public struct Reading: Equatable, Sendable {
    /// Palm rest surface, °C.
    public var palm: Double?
    /// Hottest battery cell, °C.
    public var battery: Double?
    /// Hottest known point on the chip, °C.
    public var chip: Double?
    /// Power used by the whole Mac, watts.
    public var watts: Double?
    public var onCharger: Bool
    /// Battery charge, percent.
    public var charge: Int?
    public var lowPowerMode: Bool
    /// Negative while the battery is draining.
    public var batteryMilliamps: Int
    /// Lid closed or display asleep: nobody is touching the Mac.
    public var unattended: Bool
    /// macOS reports thermal pressure.
    public var hot: Bool

    public init(palm: Double?, battery: Double?, chip: Double?, watts: Double?, onCharger: Bool, charge: Int? = 100, lowPowerMode: Bool = false, batteryMilliamps: Int = 0, unattended: Bool = false, hot: Bool = false) {
        self.palm = palm
        self.battery = battery
        self.chip = chip
        self.watts = watts
        self.onCharger = onCharger
        self.charge = charge
        self.lowPowerMode = lowPowerMode
        self.batteryMilliamps = batteryMilliamps
        self.unattended = unattended
        self.hot = hot
    }
}

public final class Sensors {
    private let smc = SMC()

    public init() {}

    public func read() -> Reading {
        Reading(
            palm: hottest(["Ts0P", "Ts1P"]),
            battery: hottest(["TB0T", "TB1T", "TB2T"]),
            chip: hottest(["TVD0", "TVDP", "TCMb"], below: 150),
            watts: smc?.float("PSTR").flatMap { (0.1...300).contains($0) ? $0 : nil },
            onCharger: Self.onCharger,
            charge: (Self.property("AppleSmartBattery", "CurrentCapacity") as? NSNumber)?.intValue,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            batteryMilliamps: (Self.property("AppleSmartBattery", "InstantAmperage") as? NSNumber).map { Int($0.int64Value) } ?? 0,
            unattended: CGDisplayIsAsleep(CGMainDisplayID()) != 0
                || (Self.property("IOPMrootDomain", "AppleClamshellState") as? Bool ?? false),
            hot: ProcessInfo.processInfo.thermalState != .nominal
        )
    }

    public static var onCharger: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return type as String == kIOPSACPowerValue
    }

    /// Ignores values a working sensor could not report.
    private func hottest(_ keys: [String], below limit: Double = 90) -> Double? {
        keys.compactMap { smc?.float($0) }.filter { (1...limit).contains($0) }.max()
    }

    private static func property(_ service: String, _ key: String) -> Any? {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(service))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        return IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
