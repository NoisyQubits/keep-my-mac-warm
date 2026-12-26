import AppKit
import CoreLocation
import Foundation
import Observation
import OSLog

/// Current outdoor temperature from Open-Meteo, refreshed hourly.
/// Sends only coordinates rounded to about 10 km.
@MainActor @Observable
final class Weather: NSObject, CLLocationManagerDelegate {
    private(set) var problem: String?
    private(set) var needsPermission = false
    private var latest: (celsius: Double, at: Date)?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var lastAttempt = Date.distantPast
    @ObservationIgnored private var asked = false
    @ObservationIgnored private let log = Logger(subsystem: "local.keepwarm", category: "weather")
    @ObservationIgnored private var onUpdate: () -> Void = {}

    /// Nil when unknown or more than 3 hours old.
    var outside: Double? {
        latest.flatMap { Date.now.timeIntervalSince($0.at) < 3 * 3600 ? $0.celsius : nil }
    }

    func start(onUpdate: @escaping () -> Void) {
        self.onUpdate = onUpdate
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    func refreshIfNeeded() {
        let wait: TimeInterval = problem == nil ? 3600 : 300
        guard Date.now.timeIntervalSince(lastAttempt) > wait else { return }
        requestLocation()
    }

    private func requestLocation() {
        switch manager.authorizationStatus {
        case .notDetermined:
            needsPermission = true
            problem = "Allow location access to use the weather"
            if !asked { askForPermission() }
        case .denied, .restricted:
            needsPermission = true
            problem = "Turn on Keep Warm in System Settings > Privacy & Security > Location Services"
        default:
            needsPermission = false
            lastAttempt = .now
            manager.requestLocation()
        }
    }

    /// macOS shows its prompt once, and only for an app in front. After a refusal
    /// the only way back is System Settings, so open that instead.
    func askForPermission() {
        asked = true
        log.notice("asking, status \(self.manager.authorizationStatus.rawValue)")
        if manager.authorizationStatus == .notDetermined {
            NSApplication.shared.activate(ignoringOtherApps: true)
            manager.requestWhenInUseAuthorization()
            manager.requestLocation()
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
        }
    }

    private func fetch(latitude: Double, longitude: Double) async {
        struct Response: Decodable {
            struct Current: Decodable { let temperature_2m: Double }
            let current: Current
        }
        let place = String(format: "latitude=%.1f&longitude=%.1f", latitude, longitude)
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?\(place)&current=temperature_2m")!
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            latest = (try JSONDecoder().decode(Response.self, from: data).current.temperature_2m, .now)
            problem = nil
            log.notice("weather updated")
        } catch {
            problem = "Couldn't get the weather"
        }
        onUpdate()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            log.notice("status now \(self.manager.authorizationStatus.rawValue)")
            if self.manager.authorizationStatus != .notDetermined, lastAttempt == .distantPast { requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last?.coordinate else { return }
        let (latitude, longitude) = (place.latitude, place.longitude)
        Task { @MainActor in await fetch(latitude: latitude, longitude: longitude) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            log.notice("location failed: \(error.localizedDescription, privacy: .public)")
            if !needsPermission { problem = "Couldn't find your location" }
        }
    }
}
