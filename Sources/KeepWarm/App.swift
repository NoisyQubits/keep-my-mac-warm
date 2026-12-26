import SwiftUI
import WarmCore

struct KeepWarmApp: App {
    @State private var model = Model()

    var body: some Scene {
        MenuBarExtra("Keep Warm", systemImage: model.decision.duty > 0 ? "flame.fill" : "flame") {
            Panel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

struct Panel: View {
    @Bindable var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $model.preferences.enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep Warm").font(.headline)
                    Text(model.decision.text).font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Toggle("Match the weather", isOn: $model.preferences.followsWeather).toggleStyle(.checkbox)
                    Spacer()
                    if let outside = model.weather.outside {
                        Text("\(Int(outside.rounded()))°C outside").foregroundStyle(.secondary)
                    }
                }
                if model.preferences.followsWeather, model.weather.outside == nil {
                    Text(model.weather.problem ?? "Checking the weather…").font(.caption).foregroundStyle(.secondary)
                    if model.weather.needsPermission {
                        Button("Allow location", action: model.weather.askForPermission)
                    }
                }
            }
            .disabled(!model.preferences.enabled)

            Group {
                VStack(alignment: .leading, spacing: 4) {
                    row("On charger", Optional(model.active.target).celsius)
                    if !automatic {
                        Slider(value: $model.preferences.target, in: Controller.targets, step: 0.5) { Text("Target on charger") }
                            .labelsHidden()
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Toggle("On battery", isOn: $model.preferences.heatsOnBattery).toggleStyle(.checkbox)
                        Spacer()
                        Text(Optional(model.active.batteryTarget).celsius).foregroundStyle(.secondary)
                    }
                    if !automatic {
                        Slider(value: $model.preferences.batteryTarget, in: Controller.batteryTargets, step: 0.5) { Text("Target on battery") }
                            .labelsHidden()
                            .disabled(!model.preferences.heatsOnBattery)
                    }
                    Text("Shortens battery life per charge. Stops at \(Controller.minimumCharge)%.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(!model.preferences.enabled)

            VStack(spacing: 4) {
                row("Palm rest", model.reading.palm.celsius)
                row("Battery (limit \(Int(Controller.batteryLimit))°C)", model.reading.battery.celsius)
            }

            Divider()

            HStack {
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            if let error = model.loginError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .monospacedDigit()
        .padding(16)
        .frame(width: 290)
        .onAppear { model.menuOpen = true }
        .onDisappear { model.menuOpen = false }
    }

    private var automatic: Bool { model.preferences.followsWeather && model.weather.outside != nil }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }
}
