import SwiftUI
import StoreKit

struct SettingsView: View {
    @EnvironmentObject var store: RouteStore
    @EnvironmentObject var engine: LocationRideEngine
    @EnvironmentObject var ble: BLESensorHub
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        NavigationStack {
            Form {
                Section("Units & Planning Defaults") {
                    Picker("Measurement Units", selection: $store.unitSystem) {
                        ForEach(UnitSystem.allCases) { unit in
                            Text(unit.rawValue).tag(unit)
                        }
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Target Pace (for Wind ETA)")
                            Spacer()
                            Text("\(Int(store.defaultSpeedMph)) mph")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $store.defaultSpeedMph, in: 8...24, step: 1)
                    }

                    Toggle("Hands-Free Voice Turn-by-Turn", isOn: $engine.voiceEnabled)
                }

                Section("BLE Sensors & Garmin Varia Radar") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CoreBluetooth Sensor Hub")
                                .font(.subheadline.weight(.semibold))
                            Text("Supports BLE Heart Rate, Speed/Cadence, Power Meters & Garmin Varia RTL515/RVR315/RCT715.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(ble.isScanning ? "Stop" : "Scan") {
                            if ble.isScanning { ble.stopScanning() } else { ble.startScanning() }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if ble.sensors.isEmpty {
                        Text(ble.isScanning ? "Scanning for nearby cycling BLE sensors..." : "Tap Scan with your sensor awake to pair.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(ble.sensors) { sensor in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(sensor.name).font(.subheadline.weight(.semibold))
                                    Text(sensor.typeLabel).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(sensor.isConnected ? "Disconnect" : "Connect") {
                                    ble.toggleConnection(for: sensor.id)
                                }
                                .buttonStyle(.bordered)
                                .tint(sensor.isConnected ? .green : .accentColor)
                            }
                        }
                    }
                }

                // Rule 7: Un-gated native Apple Rating & Review Card
                Section("Support RidePlot") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "star.leadinghalf.filled")
                                .font(.title2)
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Rate RidePlot on the App Store")
                                    .font(.subheadline.weight(.bold))
                                Text("Your feedback directly shapes upcoming cycling maps, ClimbPro, and sensor features.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            requestReview()
                        } label: {
                            Label("Leave a Rating or Review", systemImage: "star.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 4)
                }

                Section("About RidePlot") {
                    LabeledContent("Version", value: "1.0.0")
                    LabeledContent("Edge Gateway", value: "rideplot-edge.mohalex.workers.dev")
                    LabeledContent("Copyright", value: "2026 A. Alex Mohit")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
