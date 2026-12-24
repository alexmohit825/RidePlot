import SwiftUI
import StoreKit

struct SettingsView: View {
    @EnvironmentObject var store: RouteStore
    @EnvironmentObject var engine: LocationRideEngine
    @EnvironmentObject var ble: BLESensorHub
    @EnvironmentObject var healthKit: HealthKitSyncService
    @EnvironmentObject var strava: StravaSyncService
    @Environment(\.requestReview) private var requestReview
    @AppStorage("rideplot_hide_quickstart") private var hideQuickStart: Bool = false
    @Binding var showQuickStart: Bool

    @State private var showStravaConfig: Bool = false
    @State private var healthError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Quick-Start Guide") {
                    Toggle("Show \"How RidePlot Works\" on Launch", isOn: Binding(
                        get: { !hideQuickStart },
                        set: { hideQuickStart = !$0 }
                    ))
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { showQuickStart = true }
                    } label: {
                        Label("View Simple How-To Guide Now", systemImage: "questionmark.circle.fill")
                    }
                }

                Section("Connected Apps & Health") {
                    // Apple Health (HealthKit)
                    HStack {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Apple Health & Fitness")
                                    .font(.subheadline.weight(.semibold))
                                Text(healthKit.isAuthorized ? "Authorized · Syncs workouts & GPS maps" : "Sync completed cycling rides & routes")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(.red)
                        }
                        Spacer()
                        Button(healthKit.isAuthorized ? "Connected" : "Connect") {
                            Task {
                                do {
                                    try await healthKit.requestAuthorization()
                                    healthError = nil
                                } catch {
                                    healthError = error.localizedDescription
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(healthKit.isAuthorized ? .green : .red)
                    }

                    Toggle("Auto-Sync Rides to Apple Health", isOn: $healthKit.autoSyncEnabled)

                    if let msg = healthKit.lastSyncMessage {
                        Text(msg).font(.caption).foregroundStyle(.green)
                    }
                    if let err = healthError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }

                    // Garmin Connect / Wahoo ELEMNT / Strava GPX Export
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Strava · Garmin Connect · Wahoo · Komoot")
                                .font(.subheadline.weight(.semibold))
                            Text("Export any planned route or recorded ride as a standard GPX file in 1 tap from Plan or Library to open directly in Strava, Garmin Connect, or Wahoo ELEMNT.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                            .foregroundStyle(.cyan)
                    }

                    // Optional Advanced Strava Personal API Auto-Upload (tucked cleanly for power users)
                    DisclosureGroup("Advanced: Personal Strava API Auto-Upload") {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Strava Direct Upload")
                                        .font(.subheadline.weight(.semibold))
                                    Text(strava.isConnected ? "Connected as \(strava.athleteName ?? "Cyclist")" : "Optional OAuth upload using your personal Strava API key")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "flame.fill")
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            if strava.isConnected {
                                Button("Disconnect", role: .destructive) {
                                    strava.disconnect()
                                }
                                .buttonStyle(.bordered)
                            } else {
                                Button("Configure") {
                                    showStravaConfig = true
                                }
                                .buttonStyle(.bordered)
                                .tint(.orange)
                            }
                        }

                        if strava.isConnected {
                            Toggle("Auto-Upload Rides to Strava", isOn: $strava.autoUploadEnabled)
                        }
                        if let msg = strava.statusMessage {
                            Text(msg).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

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
            .sheet(isPresented: $showStravaConfig) {
                NavigationStack {
                    Form {
                        Section("Strava API App Credentials") {
                            TextField("Client ID", text: $strava.clientID)
                                .keyboardType(.numberPad)
                            SecureField("Client Secret", text: $strava.clientSecret)
                            Text("Create a free personal Strava API app at strava.com/settings/api and set Authorization Callback Domain to: rideplot")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Section {
                            Button {
                                showStravaConfig = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    strava.connect()
                                }
                            } label: {
                                Label("Authorize with Strava", systemImage: "flame.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                        }
                    }
                    .navigationTitle("Connect Strava")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { showStravaConfig = false }
                        }
                    }
                }
            }
        }
    }
}
