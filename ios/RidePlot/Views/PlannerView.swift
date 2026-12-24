import SwiftUI
import CoreLocation
import UIKit

struct PlannerView: View {
    @EnvironmentObject var store: RouteStore
    @EnvironmentObject var engine: LocationRideEngine
    @Binding var selectedTab: Int
    @Binding var showQuickStart: Bool

    @State private var selectedProfile: RideProfile = .gravel
    @State private var mapLayer: MapLayerStyle = .standard
    @State private var colorOverlay: RouteColorOverlay = .ember
    @State private var waypoints: [RouteWaypoint] = []
    @State private var activeDraft: SavedRoute?
    @State private var pois: [CorridorPOI] = []
    @State private var scrubSample: ElevationSample?
    @State private var fitTrigger: Int = 0
    @State private var centerOnUserTrigger: Int = 0
    @State private var followHeading: Bool = false

    @State private var isRouting: Bool = false
    @State private var isSearchingPOIs: Bool = false
    @State private var isCachingOffline: Bool = false
    @State private var cacheProgress: Double = 0
    @State private var errorMessage: String?

    @State private var inspectorTab: Int = 0
    @State private var isDrawerExpanded: Bool = true
    @State private var showSaveSheet: Bool = false
    @State private var routeNameInput: String = ""
    @State private var showCustomCueAlert: Bool = false
    @State private var customCueText: String = ""
    @State private var shareGPXURL: URL?
    @State private var showShareSheet: Bool = false

    var body: some View {
        ZStack(alignment: .top) {
            MapCanvasView(
                mapLayer: mapLayer,
                colorOverlay: colorOverlay,
                waypoints: waypoints,
                geometry: activeDraft?.geometry ?? [],
                elevationProfile: activeDraft?.elevationProfile ?? [],
                climbs: activeDraft?.climbs ?? [],
                pois: pois,
                scrubCoordinate: scrubSample.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) },
                followUserHeading: followHeading,
                fitTrigger: fitTrigger,
                centerOnUserTrigger: centerOnUserTrigger,
                onMapTap: { coord in
                    waypoints.append(RouteWaypoint(lat: coord.latitude, lon: coord.longitude))
                    if waypoints.count >= 2 {
                        computeRoute()
                    }
                }
            )
            .ignoresSafeArea(edges: .top)

            // Top Floating Toolbar: Profiles + Map Layer + Route Color
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(RideProfile.allCases) { profile in
                            Button {
                                selectedProfile = profile
                                if waypoints.count >= 2 { computeRoute() }
                            } label: {
                                Label(profile.title, systemImage: profile.icon)
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(selectedProfile == profile ? Color.accentColor : Color.black.opacity(0.72), in: Capsule())
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }

                HStack(spacing: 6) {
                    Menu {
                        ForEach(MapLayerStyle.allCases) { layer in
                            Button(layer.rawValue) { mapLayer = layer }
                        }
                    } label: {
                        Label(mapLayer.rawValue, systemImage: "map.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }

                    Button {
                        colorOverlay = colorOverlay == .ember ? .grade : .ember
                    } label: {
                        Label(colorOverlay == .grade ? "Grade Color" : "Route Line", systemImage: "paintpalette.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(colorOverlay == .grade ? Color.orange.opacity(0.88) : Color.black.opacity(0.65), in: Capsule())
                            .foregroundStyle(.white)
                    }

                    Spacer()

                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { showQuickStart = true }
                    } label: {
                        Image(systemName: "questionmark")
                            .font(.caption.weight(.black))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Color.black.opacity(0.75), in: Circle())
                    }
                    .accessibilityLabel("How RidePlot Works")

                    // RWGPS Surgical Route Tools
                    if !waypoints.isEmpty {
                        toolButton(icon: "arrow.uturn.backward") {
                            _ = waypoints.popLast()
                            if waypoints.count >= 2 { computeRoute() } else { activeDraft = nil; pois = [] }
                        }
                        if waypoints.count >= 2 {
                            toolButton(icon: "arrow.left.arrow.right") {
                                waypoints.reverse()
                                computeRoute()
                            }
                            toolButton(icon: "repeat") {
                                // Out & Back loop back to Start
                                if let first = waypoints.first, let last = waypoints.last,
                                   (abs(first.lat - last.lat) > 0.0002 || abs(first.lon - last.lon) > 0.0002) {
                                    waypoints.append(RouteWaypoint(lat: first.lat, lon: first.lon, name: "Return"))
                                    computeRoute()
                                }
                            }
                        }
                        toolButton(icon: "trash") {
                            waypoints.removeAll()
                            activeDraft = nil
                            pois.removeAll()
                            errorMessage = nil
                        }
                    }
                }
                .padding(.horizontal, 12)

                if isRouting {
                    HStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("Plotting \(selectedProfile.title) route, surfaces, climbs & wind...")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.82), in: Capsule())
                }

                if let err = errorMessage {
                    Text(err)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.red.opacity(0.9), in: Capsule())
                }
            }
            .padding(.top, 8)

            // Floating Right-Edge 1-Tap "Center on Me" GPS Button
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Button {
                            let generator = UIImpactFeedbackGenerator(style: .medium)
                            generator.impactOccurred()
                            centerOnUserTrigger += 1
                        } label: {
                            Image(systemName: "location.fill")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 46, height: 46)
                                .background(Color.accentColor, in: Circle())
                                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                        }
                        .accessibilityLabel("Center map on my location")

                        Button {
                            followHeading.toggle()
                        } label: {
                            Image(systemName: followHeading ? "location.north.line.fill" : "safari")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(followHeading ? .cyan : .white)
                                .frame(width: 40, height: 40)
                                .background(Color.black.opacity(0.75), in: Circle())
                                .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
                        }
                        .accessibilityLabel("Toggle compass heading follow")
                    }
                    .padding(.trailing, 14)
                    .padding(.bottom, activeDraft != nil && isDrawerExpanded ? 320 : 120)
                }
            }

            // Bottom Intelligence Drawer (Komoot + RWGPS + ClimbPro + Weather)
            VStack {
                Spacer()
                if let route = activeDraft {
                    routeInspectorDrawer(route: route)
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "hand.tap.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(waypoints.isEmpty
                             ? "Tap map to plot Start, or load a sample route."
                             : "Tap a second point on the map to plot your \(selectedProfile.title) route.")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        if waypoints.isEmpty {
                            Button("Demo Route") {
                                let demo = SampleRoutes.palouseGravelLoop()
                                selectedProfile = demo.profile
                                waypoints = demo.waypoints
                                activeDraft = demo
                                isDrawerExpanded = true
                                fitTrigger += 1
                            }
                            .font(.caption.weight(.bold))
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
        }
        .alert("Save Route", isPresented: $showSaveSheet) {
            TextField("Route name", text: $routeNameInput)
            Button("Save") {
                if var route = activeDraft {
                    route.name = routeNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "\(selectedProfile.title) Route"
                        : routeNameInput
                    store.saveRoute(route)
                    activeDraft = route
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Add Custom Cue", isPresented: $showCustomCueAlert) {
            TextField("e.g., Water fountain on left", text: $customCueText)
            Button("Add Cue") {
                addCustomCueToDraft()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showShareSheet) {
            if let url = shareGPXURL {
                ActivityShareView(activityItems: [url])
            }
        }
    }

    private func toolButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color.black.opacity(0.75), in: Circle())
        }
    }

    @ViewBuilder
    private func routeInspectorDrawer(route: SavedRoute) -> some View {
        VStack(spacing: 10) {
            // Drawer Header + Summary Stats
            HStack(alignment: .center, spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.3)) { isDrawerExpanded.toggle() }
                } label: {
                    Image(systemName: isDrawerExpanded ? "chevron.down.circle.fill" : "chevron.up.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(store.unitSystem.formatDistance(route.distanceMeters))
                            .font(.headline.weight(.black))
                        Text("+\(store.unitSystem.formatElevation(route.elevationGainMeters))")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.orange)
                        Text(route.ltsLabel)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(route.ltsColor.opacity(0.2), in: Capsule())
                            .foregroundStyle(route.ltsColor)
                    }
                    Text("\(route.climbs.count) climbs · \(route.cues.count) cues · ~\(Int(route.estimatedDurationSeconds / 60)) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    engine.loadRoute(route)
                    selectedTab = 1
                } label: {
                    Label("Ride", systemImage: "play.fill")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
            }

            if isDrawerExpanded {
                // Quick Action Bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        actionPill(icon: "bookmark.fill", label: "Save") {
                            routeNameInput = route.name
                            showSaveSheet = true
                        }
                        actionPill(icon: "magnifyingglass", label: isSearchingPOIs ? "Searching..." : "POIs Along Route") {
                            searchPOIs(for: route)
                        }
                        actionPill(icon: "plus.bubble.fill", label: "Add Cue") {
                            customCueText = ""
                            showCustomCueAlert = true
                        }
                        actionPill(
                            icon: route.offlineCorridorCached ? "checkmark.icloud.fill" : "icloud.and.arrow.down.fill",
                            label: isCachingOffline ? "\(Int(cacheProgress * 100))%" : (route.offlineCorridorCached ? "Offline Ready" : "Save Offline")
                        ) {
                            cacheOfflineTiles(for: route)
                        }
                        actionPill(icon: "square.and.arrow.up", label: "Export GPX") {
                            exportGPX(route)
                        }
                    }
                }

                Picker("Inspector", selection: $inspectorTab) {
                    Text("Surface & Wind").tag(0)
                    Text("Elevation").tag(1)
                    Text("Cues (\(route.cues.count))").tag(2)
                    Text("POIs (\(pois.count))").tag(3)
                }
                .pickerStyle(.segmented)

                ScrollView {
                    VStack(spacing: 10) {
                        if inspectorTab == 0 {
                            SurfaceWaytypeBar(title: "Surface Breakdown", slices: route.surfaceBreakdown, units: store.unitSystem)
                            SurfaceWaytypeBar(title: "Waytype Breakdown", slices: route.waytypeBreakdown, units: store.unitSystem)
                            WeatherRibbonCard(weather: route.weather, units: store.unitSystem)
                        } else if inspectorTab == 1 {
                            ElevationClimbChart(
                                samples: route.elevationProfile,
                                climbs: route.climbs,
                                units: store.unitSystem,
                                selectedSample: $scrubSample
                            )
                        } else if inspectorTab == 2 {
                            ForEach(route.cues) { cue in
                                HStack(spacing: 10) {
                                    Image(systemName: cue.sfSymbol)
                                        .foregroundStyle(cue.isCustom ? .cyan : .orange)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cue.instruction)
                                            .font(.subheadline.weight(.semibold))
                                        Text("@ \(store.unitSystem.formatDistance(cue.distanceFromStartMeters))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                            }
                        } else {
                            if pois.isEmpty {
                                Text("Tap \"POIs Along Route\" above to find cafes, bike shops, and parks along this route.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 16)
                            } else {
                                ForEach(pois) { poi in
                                    HStack(spacing: 10) {
                                        Image(systemName: poi.icon)
                                            .foregroundStyle(poi.tint)
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(poi.name)
                                                .font(.subheadline.weight(.semibold))
                                            Text("@ \(store.unitSystem.formatDistance(poi.distanceAlongRouteMeters)) · \(poi.distanceOffRouteMeters)m off route")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button("+ Waypoint") {
                                            waypoints.insert(RouteWaypoint(lat: poi.lat, lon: poi.lon, name: poi.name), at: max(1, waypoints.count - 1))
                                            computeRoute()
                                        }
                                        .font(.caption2.weight(.bold))
                                        .buttonStyle(.bordered)
                                    }
                                    .padding(10)
                                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: 240)
            }
        }
        .padding(14)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private func actionPill(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground), in: Capsule())
        }
    }

    private func computeRoute() {
        let currentWPs = waypoints
        let profile = selectedProfile
        let speed = store.defaultSpeedMph
        isRouting = true
        errorMessage = nil

        Task {
            defer {
                Task { @MainActor in isRouting = false }
            }
            do {
                let res = try await RidePlotAPI.shared.buildRoute(
                    waypoints: currentWPs,
                    profile: profile,
                    avgSpeedMph: speed
                )
                let built = SavedRoute(
                    id: activeDraft?.id ?? UUID(),
                    name: activeDraft?.name ?? "\(profile.title) Route",
                    createdAt: Date(),
                    profile: profile,
                    distanceMeters: res.distanceMeters,
                    estimatedDurationSeconds: res.estimatedDurationSeconds,
                    elevationGainMeters: res.elevationGainMeters,
                    elevationLossMeters: res.elevationLossMeters,
                    trafficStressScore: res.trafficStressScore,
                    waypoints: currentWPs,
                    geometry: res.geometry,
                    elevationProfile: res.elevationProfile,
                    surfaceBreakdown: res.surfaceBreakdown,
                    waytypeBreakdown: res.waytypeBreakdown,
                    climbs: res.climbs,
                    cues: res.cues,
                    weather: res.weather,
                    offlineCorridorCached: false
                )
                await MainActor.run {
                    activeDraft = built
                    fitTrigger += 1
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func searchPOIs(for route: SavedRoute) {
        guard !isSearchingPOIs else { return }
        isSearchingPOIs = true
        Task {
            defer { Task { @MainActor in isSearchingPOIs = false } }
            do {
                let found = try await RidePlotAPI.shared.fetchCorridorPOIs(points: route.geometry, radiusMeters: 1000)
                await MainActor.run {
                    pois = found
                    inspectorTab = 3
                }
            } catch {
                await MainActor.run { errorMessage = error.localizedDescription }
            }
        }
    }

    private func cacheOfflineTiles(for route: SavedRoute) {
        guard !isCachingOffline else { return }
        isCachingOffline = true
        cacheProgress = 0
        let layer = mapLayer == .opentopo ? MapLayerStyle.opentopo : MapLayerStyle.cyclosm
        Task {
            defer { Task { @MainActor in isCachingOffline = false } }
            _ = await CachingCyclingTileOverlay.preCacheCorridor(for: route.geometry, style: layer) { p in
                cacheProgress = p
            }
            await MainActor.run {
                if var updated = activeDraft {
                    updated.offlineCorridorCached = true
                    activeDraft = updated
                    store.saveRoute(updated)
                }
            }
        }
    }

    private func addCustomCueToDraft() {
        let text = customCueText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, var route = activeDraft, !route.geometry.isEmpty else { return }
        let targetPt = scrubSample.map { RoutePoint(lat: $0.lat, lon: $0.lon, cumDist: $0.cumDist) }
            ?? route.geometry[route.geometry.count / 2]
        let cue = NavigationCue(
            id: UUID().uuidString,
            index: route.cues.count,
            distanceFromStartMeters: targetPt.cumDist,
            instruction: text,
            verbalInstruction: text,
            streetNames: nil,
            maneuverType: 0,
            lat: targetPt.lat,
            lon: targetPt.lon,
            isCustom: true
        )
        route.cues.append(cue)
        route.cues.sort { $0.distanceFromStartMeters < $1.distanceFromStartMeters }
        activeDraft = route
        inspectorTab = 2
    }

    private func exportGPX(_ route: SavedRoute) {
        let xml = GPXCodec.exportRoute(route)
        let safeName = route.name.replacingOccurrences(of: " ", with: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).gpx")
        try? xml.write(to: url, atomically: true, encoding: .utf8)
        shareGPXURL = url
        showShareSheet = true
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    let activityItems: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
