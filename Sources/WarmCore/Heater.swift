import Foundation
import Synchronization

/// Turns electricity into heat with CPU work.
/// `duty` is the fraction of time each worker is busy. At 0 there are no threads at all.
public final class Heater {
    private final class Run: Sendable {
        let duty = Atomic<Double>(0)
        let deadline = Atomic<UInt64>(0)

        func update(duty: Double) {
            deadline.store(DispatchTime.now().uptimeNanoseconds + Heater.timeout, ordering: .relaxed)
            self.duty.store(duty, ordering: .relaxed)
        }
    }

    /// Workers quit by themselves if nobody confirms the duty for this long,
    /// so a stuck control loop can never leave the heater on.
    private static let timeout: UInt64 = 20_000_000_000

    private static let period = 0.1
    private let qos: QualityOfService
    private let workers: Int
    private var run: Run?

    /// Lower priorities get confined to the efficiency cores, which top out around 11 W for the whole Mac.
    /// The interface still runs first, and the controller backs off when other work draws power.
    public init(qos: QualityOfService = .default, workers: Int = ProcessInfo.processInfo.activeProcessorCount) {
        self.qos = qos
        self.workers = workers
    }

    deinit { stop() }

    public func set(duty: Double) {
        let duty = min(max(duty, 0), 1)
        guard duty > 0.01 else { return stop() }
        if let run {
            run.update(duty: duty)
            return
        }
        let run = Run()
        run.update(duty: duty)
        self.run = run
        for _ in 0..<workers {
            let thread = Thread { Self.work(run) }
            thread.qualityOfService = qos
            thread.name = "heater"
            thread.start()
        }
    }

    public func stop() {
        run?.duty.store(0, ordering: .relaxed)
        run = nil
    }

    private static func work(_ run: Run) {
        var a = SIMD8<Float>(repeating: 1.0001), b = SIMD8<Float>(repeating: 0.9999)
        var c = SIMD8<Float>(repeating: 0.5), d = SIMD8<Float>(repeating: 0.25)
        while true {
            let duty = run.duty.load(ordering: .relaxed)
            let start = DispatchTime.now().uptimeNanoseconds
            guard duty > 0, start < run.deadline.load(ordering: .relaxed) else { break }
            let busy = UInt64(duty * period * 1e9)
            while DispatchTime.now().uptimeNanoseconds - start < busy {
                for _ in 0..<2_000 {
                    a = (b * c).addingProduct(a, 0.5)
                    b = (c * d).addingProduct(b, 0.5)
                    c = (d * a).addingProduct(c, 0.5)
                    d = (a * b).addingProduct(d, 0.5)
                }
            }
            if duty < 1 { Thread.sleep(forTimeInterval: (1 - duty) * period) }
        }
        // Uses the result so the optimizer cannot delete the loop.
        withExtendedLifetime(a + b + c + d) {}
    }
}
