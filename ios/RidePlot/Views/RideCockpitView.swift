import SwiftUI
import StoreKit
import UIKit

struct RideCockpitView: View {
    @EnvironmentObject var store: RouteStore
    @EnvironmentObject var engine: LocationRideEngine
    @EnvironmentObject var ble: BLESensorHub
    @EnvironmentObject var healthKit: HealthKitSyncService
    @EnvironmentObject var strava: StravaSyncService
    @Environment(\.requestReview) private var requestReview

    @State private var cockpitMode: Int = 1 // 0 = Map, 1 = Split, 2 = Pro Data Grid
    @State private var oledBatteryMode: Bool = false
    @State private var mapLayer: MapLayerStyle = .standard
    @State private var centerOnUserTrigger: Int = 0
    @State private var followHeading: Bool = true
    @State private var showFinishConfirm: Bool = false
    @State private var showBeaconShare: Bool = false

    var body: some View {
        ZStack(alignment: .trailing) {
            VStack(spacing: 0) {
                // Top Turn-by-Turn Navigation Header
                navigationBanner

                if cockpitMode == 0 {
                    mapPane
                } else if cockpitMode == 1 {
                    mapPane
                        .frame(maxHeight: .infinity)
                    telemetryCompactBar
                } else {
                    proDataGrid
                }

                // Live ClimbPro Auto-Drawer
                if let climb = engine.activeClimb {
                    VStack(spacing: 4) {
                        HStack {
                            Label("CLIMBPRO LIVE", systemImage: "mountain.2.fill")
                                .font(.caption2.weight(.black))
                                .foregroundStyle(.orange)
                            Spacer()
                            Text("\(store.unitSystem.formatShortDistance(engine.distanceToClimbSummitMeters)) left · +\(store.unitSystem.formatElevation(engine.climbElevationRemainingMeters))")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.cyan)
                        }
                        ClimbProCard(
                            climb: climb,
                            units: store.unitSystem,
                            progressFraction: engine.climbProgressFraction
                        )
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .background(oledBatteryMode ? Color.black : Color(.systemBackground))
                }

                // Handlebar Bottom Control Deck
                controlDeck
            }
            .background(oledBatteryMode ? Color.black : Color(.systemBackground))

            // Live Garmin Varia Radar Threat Rail on Right Edge
            VariaRadarStrip(isConnected: ble.isVariaConnected, threats: ble.radarThreats)
                .padding(.trailing, 8)
                .padding(.vertical, 90)
        }
        .alert("Finish & Save Ride?", isPresented: $showFinishConfirm) {
            Button("Save Ride") {
                if let saved = engine.finishRide(store: store) {
                    Task {
                        if healthKit.autoSyncEnabled {
                            try? await healthKit.saveRide(saved)
                        }
                        if strava.isConnected && strava.autoUploadEnabled {
                            try? await strava.uploadRide(saved)
                        }
                    }
                    if store.completedRideCount >= 3 {
                        requestReview()
                    }
                }
            }
            Button("Keep Riding", role: .cancel) {}
        }
        .sheet(isPresented: $showBeaconShare) {
            if let urlStr = engine.beaconLiveURL, let url = URL(string: urlStr) {
                ActivityShareView(activityItems: ["Follow my live ride on RidePlot: \(urlStr)", url])
            }
        }
    }

    private var navigationBanner: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                if let cue = engine.nextCue {
                    Image(systemName: cue.sfSymbol)
                        .font(.title2.weight(.black))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(engine.isOffCourse ? Color.red : Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.isOffCourse
                             ? "OFF COURSE (\(Int(engine.offCourseDistanceMeters))m)"
                             : store.unitSystem.formatShortDistance(engine.distanceToNextCueMeters))
                            .font(.headline.weight(.black))
                            .foregroundStyle(engine.isOffCourse ? .red : .primary)
                        Text(cue.instruction)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                    }
                } else {
                    Image(systemName: "bicycle.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.activeRoute?.name ?? "Free Ride Cockpit")
                            .font(.headline.weight(.bold))
                        Text(engine.isRecording ? "Recording GPS & Sensors" : "Load a route in Plan or tap Start")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    oledBatteryMode.toggle()
                } label: {
                    Image(systemName: oledBatteryMode ? "battery.100.bolt" : "moon.fill")
                        .font(.subheadline.weight(.bold))
                        .padding(8)
                        .background(oledBatteryMode ? Color.green.opacity(0.25) : Color(.secondarySystemBackground), in: Circle())
                        .foregroundStyle(oledBatteryMode ? .green : .primary)
                }
            }

            HStack(spacing: 8) {
                Picker("Cockpit View", selection: $cockpitMode) {
                    Text("Map").tag(0)
                    Text("Split").tag(1)
                    Text("Data Grid").tag(2)
                }
                .pickerStyle(.segmented)

                Button {
                    engine.voiceEnabled.toggle()
                } label: {
                    Image(systemName: engine.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.caption.weight(.bold))
                        .padding(8)
                        .background(Color(.secondarySystemBackground), in: Circle())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(oledBatteryMode ? Color.black : Color(.systemBackground))
    }

    private var mapPane: some View {
        ZStack(alignment: .bottomTrailing) {
            MapCanvasView(
                mapLayer: mapLayer,
                colorOverlay: .grade,
                waypoints: engine.activeRoute?.waypoints ?? [],
                geometry: engine.activeRoute?.geometry ?? [],
                elevationProfile: engine.activeRoute?.elevationProfile ?? [],
                climbs: engine.activeRoute?.climbs ?? [],
                pois: [],
                scrubCoordinate: nil,
                followUserHeading: followHeading,
                fitTrigger: 0,
                centerOnUserTrigger: centerOnUserTrigger,
                onMapTap: nil
            )

            Button {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
                followHeading = true
                centerOnUserTrigger += 1
            } label: {
                Image(systemName: "location.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.accentColor, in: Circle())
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            }
            .padding(12)
            .accessibilityLabel("Recenter on rider location")
        }
    }

    private var telemetryCompactBar: some View {
        HStack(spacing: 0) {
            metricCell(label: store.unitSystem.speedUnit.uppercased(), value: store.unitSystem.formatSpeed(engine.currentSpeedMps), highlight: true)
            metricCell(label: "DISTANCE", value: store.unitSystem.formatDistance(engine.distanceMeters))
            metricCell(label: "GRADE", value: String(format: "%.1f%%", engine.currentGradePct))
            metricCell(label: "TIME", value: formatTimer(engine.movingSeconds))
        }
        .padding(.vertical, 10)
        .background(oledBatteryMode ? Color.black : Color(.secondarySystemBackground))
    }

    private var proDataGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                bigTile(title: "SPEED (\(store.unitSystem.speedUnit.uppercased()))", value: store.unitSystem.formatSpeed(engine.currentSpeedMps), accent: Color.accentColor)
                bigTile(title: "GRADE", value: String(format: "%.1f%%", engine.currentGradePct), accent: .orange)
                bigTile(title: "DISTANCE", value: store.unitSystem.formatDistance(engine.distanceMeters), accent: .cyan)
                bigTile(title: "ASCENT", value: "+\(store.unitSystem.formatElevation(engine.elevationGainMeters))", accent: .green)
                bigTile(title: "MOVING TIME", value: formatTimer(engine.movingSeconds), accent: .primary)
                bigTile(title: "AVG SPEED", value: store.unitSystem.formatSpeed(engine.movingSeconds > 5 ? engine.distanceMeters / engine.movingSeconds : 0), accent: .primary)
                bigTile(title: "HEART RATE", value: ble.heartRateBpm.map { "\($0) bpm" } ?? "--", accent: .red)
                bigTile(title: "POWER", value: ble.powerWatts.map { "\($0) W" } ?? "--", accent: .yellow)
                bigTile(title: "CADENCE", value: ble.cadenceRpm.map { "\($0) rpm" } ?? "--", accent: .mint)
                bigTile(title: "VARIA RADAR", value: ble.isVariaConnected ? (ble.radarThreats.isEmpty ? "CLEAR" : "\(ble.radarThreats.count) CAR") : "Not Paired", accent: ble.radarThreats.isEmpty ? .green : .red)
            }
            .padding(12)
        }
        .background(oledBatteryMode ? Color.black : Color(.systemBackground))
    }

    private var controlDeck: some View {
        HStack(spacing: 10) {
            // Live Safety Beacon Button
            Button {
                if engine.isBeaconActive {
                    if engine.beaconLiveURL != nil { showBeaconShare = true }
                } else {
                    engine.startBeacon()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        if engine.beaconLiveURL != nil { showBeaconShare = true }
                    }
                }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: engine.isBeaconActive ? "dot.radiowaves.left.and.right" : "shield.lefthalf.filled")
                        .font(.subheadline.weight(.bold))
                    Text(engine.isBeaconActive ? "Live" : "Beacon")
                        .font(.caption2.weight(.semibold))
                }
                .frame(width: 58, height: 48)
                .background(engine.isBeaconActive ? Color.green.opacity(0.25) : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(engine.isBeaconActive ? .green : .primary)
            }

            if !engine.isRecording {
                Button {
                    engine.startRide()
                } label: {
                    Label("START RIDE", systemImage: "play.fill")
                        .font(.headline.weight(.black))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
            } else {
                Button {
                    engine.togglePause()
                } label: {
                    Label(engine.isPaused ? "RESUME" : "PAUSE", systemImage: engine.isPaused ? "play.fill" : "pause.fill")
                        .font(.headline.weight(.black))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(engine.isPaused ? Color.green : Color.orange, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }

                Button {
                    showFinishConfirm = true
                } label: {
                    Label("STOP", systemImage: "stop.fill")
                        .font(.headline.weight(.black))
                        .frame(width: 96, height: 48)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(oledBatteryMode ? Color.black : Color(.systemBackground))
    }

    private func metricCell(label: String, value: String, highlight: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.black).monospacedDigit())
                .foregroundStyle(highlight ? Color.accentColor : .primary)
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func bigTile(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 30, weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(accent)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(oledBatteryMode ? Color(white: 0.08) : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func formatTimer(_ seconds: Double) -> String {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}
