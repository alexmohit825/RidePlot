import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var store: RouteStore
    @EnvironmentObject var engine: LocationRideEngine
    @EnvironmentObject var healthKit: HealthKitSyncService
    @EnvironmentObject var strava: StravaSyncService
    @Binding var selectedTab: Int

    @State private var segment: Int = 0
    @State private var showGPXImporter: Bool = false
    @State private var importError: String?
    @State private var syncBanner: String?
    @State private var shareURL: URL?
    @State private var showShare: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Library", selection: $segment) {
                    Text("Saved Routes (\(store.savedRoutes.count))").tag(0)
                    Text("Recorded Rides (\(store.recordedRides.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                if let err = importError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.bottom, 6)
                }

                if let banner = syncBanner {
                    Text(banner)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.bottom, 6)
                }

                if segment == 0 {
                    routesList
                } else {
                    ridesList
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showGPXImporter = true
                    } label: {
                        Label("Import GPX", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .fileImporter(
                isPresented: $showGPXImporter,
                allowedContentTypes: [UTType(filenameExtension: "gpx") ?? .xml],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let secured = url.startAccessingSecurityScopedResource()
                    defer { if secured { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url),
                       let parsed = GPXCodec.parseGPX(data: data, defaultName: url.deletingPathExtension().lastPathComponent) {
                        store.saveRoute(parsed)
                        importError = nil
                    } else {
                        importError = "Could not parse GPX file."
                    }
                case .failure(let error):
                    importError = error.localizedDescription
                }
            }
            .sheet(isPresented: $showShare) {
                if let url = shareURL {
                    ActivityShareView(activityItems: [url])
                }
            }
        }
    }

    private var routesList: some View {
        Group {
            if store.savedRoutes.isEmpty {
                ContentUnavailableView(
                    "No Saved Routes Yet",
                    systemImage: "map",
                    description: Text("Plot a route in the Plan tab or import a GPX file from Garmin, Wahoo, Komoot, or Ride with GPS.")
                )
            } else {
                List {
                    ForEach(store.savedRoutes) { route in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(route.name, systemImage: route.profile.icon)
                                    .font(.headline)
                                Spacer()
                                if route.offlineCorridorCached {
                                    Image(systemName: "checkmark.icloud.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                            HStack(spacing: 12) {
                                Text(store.unitSystem.formatDistance(route.distanceMeters))
                                    .font(.subheadline.weight(.bold))
                                Text("+\(store.unitSystem.formatElevation(route.elevationGainMeters))")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.orange)
                                Text(route.ltsLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(route.ltsColor)
                            }
                            HStack(spacing: 10) {
                                Button {
                                    engine.loadRoute(route)
                                    selectedTab = 1
                                } label: {
                                    Label("Ride Now", systemImage: "play.fill")
                                        .font(.caption.weight(.bold))
                                }
                                .buttonStyle(.borderedProminent)

                                Button {
                                    let xml = GPXCodec.exportRoute(route)
                                    let safe = route.name.replacingOccurrences(of: " ", with: "_")
                                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).gpx")
                                    try? xml.write(to: url, atomically: true, encoding: .utf8)
                                    shareURL = url
                                    showShare = true
                                } label: {
                                    Label("Export GPX", systemImage: "square.and.arrow.up")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.top, 2)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete(perform: store.deleteRoute)
                }
            }
        }
    }

    private var ridesList: some View {
        Group {
            if store.recordedRides.isEmpty {
                ContentUnavailableView(
                    "No Recorded Rides",
                    systemImage: "bicycle",
                    description: Text("Hit Start Ride in the Cockpit tab to log GPS tracks, climbs, and BLE sensor telemetry.")
                )
            } else {
                List {
                    ForEach(store.recordedRides) { ride in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(ride.title).font(.headline)
                                Spacer()
                                Text(ride.startedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 12) {
                                Text(store.unitSystem.formatDistance(ride.distanceMeters))
                                    .font(.subheadline.weight(.bold))
                                Text("+\(store.unitSystem.formatElevation(ride.elevationGainMeters))")
                                    .foregroundStyle(.orange)
                                Text("\(store.unitSystem.formatSpeed(ride.avgSpeedMps)) \(store.unitSystem.speedUnit) avg")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.caption)

                            HStack(spacing: 8) {
                                Button {
                                    Task {
                                        do {
                                            try await healthKit.saveRide(ride)
                                            syncBanner = "Saved to Apple Health!"
                                        } catch {
                                            importError = error.localizedDescription
                                        }
                                    }
                                } label: {
                                    Label("Apple Health", systemImage: "heart.fill")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .tint(.red)

                                if strava.isConnected {
                                    Button {
                                        Task {
                                            do {
                                                try await strava.uploadRide(ride)
                                                syncBanner = "Uploaded to Strava!"
                                            } catch {
                                                importError = error.localizedDescription
                                            }
                                        }
                                    } label: {
                                        Label("Strava", systemImage: "arrow.up.circle.fill")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(.orange)
                                }

                                Button {
                                    let xml = GPXCodec.exportRide(ride)
                                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("RidePlot_Ride.gpx")
                                    try? xml.write(to: url, atomically: true, encoding: .utf8)
                                    shareURL = url
                                    showShare = true
                                } label: {
                                    Label("GPX", systemImage: "square.and.arrow.up")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .onDelete(perform: store.deleteRide)
                }
            }
        }
    }
}
