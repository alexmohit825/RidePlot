import SwiftUI
import MapKit
import CoreLocation

final class CachingCyclingTileOverlay: MKTileOverlay {
    let styleKey: String
    private let cacheFolder: URL

    init(style: MapLayerStyle) {
        self.styleKey = style.rawValue
        let template: String
        switch style {
        case .opentopo:
            template = "https://a.tile.opentopomap.org/{z}/{x}/{y}.png"
        default:
            template = "https://a.tile-cyclosm.openstreetmap.fr/cyclosm/{z}/{x}/{y}.png"
        }

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.cacheFolder = caches.appendingPathComponent("RidePlotTiles/\(style.rawValue)", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.cacheFolder, withIntermediateDirectories: true)

        super.init(urlTemplate: template)
        self.canReplaceMapContent = true
        self.maximumZ = style == .opentopo ? 17 : 18
        self.minimumZ = 2
    }

    private func localTileURL(for path: MKTileOverlayPath) -> URL {
        cacheFolder.appendingPathComponent("\(path.z)_\(path.x)_\(path.y).png")
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let localURL = localTileURL(for: path)
        if let cached = try? Data(contentsOf: localURL) {
            result(cached, nil)
            return
        }

        let remoteURL = url(forTilePath: path)
        var req = URLRequest(url: remoteURL)
        req.setValue("RidePlot-iOS/1.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            if let data, !data.isEmpty {
                try? data.write(to: localURL, options: .atomic)
                result(data, nil)
            } else {
                result(nil, error)
            }
        }.resume()
    }

    static func preCacheCorridor(for points: [RoutePoint], style: MapLayerStyle = .cyclosm, progress: @escaping (Double) -> Void) async -> Int {
        guard !points.isEmpty else { return 0 }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appendingPathComponent("RidePlotTiles/\(style.rawValue)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let zooms = [12, 13, 14]
        var tileKeys = Set<String>()
        var tiles: [(Int, Int, Int)] = []

        for z in zooms {
            let n = pow(2.0, Double(z))
            for pt in points {
                let x = Int(floor((pt.lon + 180.0) / 360.0 * n))
                let latRad = pt.lat * .pi / 180.0
                let y = Int(floor((1.0 - log(tan(latRad) + 1.0 / cos(latRad)) / .pi) / 2.0 * n))
                for dx in -1...1 {
                    for dy in -1...1 {
                        let tx = x + dx
                        let ty = y + dy
                        let key = "\(z)_\(tx)_\(ty)"
                        if !tileKeys.contains(key) {
                            tileKeys.insert(key)
                            tiles.append((z, tx, ty))
                        }
                    }
                }
            }
        }

        let capped = Array(tiles.prefix(180))
        var downloaded = 0
        for (idx, tile) in capped.enumerated() {
            let (z, x, y) = tile
            let dest = folder.appendingPathComponent("\(z)_\(x)_\(y).png")
            if !FileManager.default.fileExists(atPath: dest.path) {
                let urlStr = style == .opentopo
                    ? "https://a.tile.opentopomap.org/\(z)/\(x)/\(y).png"
                    : "https://a.tile-cyclosm.openstreetmap.fr/cyclosm/\(z)/\(x)/\(y).png"
                if let url = URL(string: urlStr) {
                    var req = URLRequest(url: url)
                    req.setValue("RidePlot-iOS/1.0", forHTTPHeaderField: "User-Agent")
                    if let (data, _) = try? await URLSession.shared.data(for: req), !data.isEmpty {
                        try? data.write(to: dest, options: .atomic)
                        downloaded += 1
                    }
                }
            } else {
                downloaded += 1
            }
            let frac = Double(idx + 1) / Double(max(1, capped.count))
            await MainActor.run { progress(frac) }
        }
        return downloaded
    }
}

final class GradeSegmentPolyline: MKPolyline {
    var strokeColor: UIColor = UIColor(red: 1.0, green: 0.35, blue: 0.12, alpha: 1.0)
}

final class RidePlotAnnotation: NSObject, MKAnnotation {
    enum Kind {
        case waypoint(Int)
        case climb(String)
        case poi(CorridorPOI)
        case scrubCursor
    }
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let subtitle: String?
    let kind: Kind

    init(coordinate: CLLocationCoordinate2D, title: String?, subtitle: String? = nil, kind: Kind) {
        self.coordinate = coordinate
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
    }
}

struct MapCanvasView: UIViewRepresentable {
    var mapLayer: MapLayerStyle
    var colorOverlay: RouteColorOverlay
    var waypoints: [RouteWaypoint]
    var geometry: [RoutePoint]
    var elevationProfile: [ElevationSample]
    var climbs: [ClimbSegment]
    var pois: [CorridorPOI]
    var scrubCoordinate: CLLocationCoordinate2D?
    var followUserHeading: Bool = false
    var fitTrigger: Int = 0
    var centerOnUserTrigger: Int = 0
    var onMapTap: ((CLLocationCoordinate2D) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator

        // Native GPU Metal vector map gestures (120Hz silky-smooth zoom, two-finger drag, rotate, pitch)
        mapView.isZoomEnabled = true
        mapView.isScrollEnabled = true
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = true
        mapView.showsUserLocation = true
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.pointOfInterestFilter = .includingAll

        applyLayer(mapLayer, to: mapView)
        context.coordinator.lastLayer = mapLayer

        if let userLoc = LocationRideEngine.shared.currentLocation?.coordinate {
            context.coordinator.didInitialUserCenter = true
            mapView.setRegion(
                MKCoordinateRegion(center: userLoc, span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)),
                animated: false
            )
        } else {
            let fallback = CLLocationCoordinate2D(latitude: 47.5301, longitude: -122.0326)
            mapView.setRegion(
                MKCoordinateRegion(center: fallback, span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)),
                animated: false
            )
        }

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.numberOfTouchesRequired = 1
        mapView.addGestureRecognizer(tap)
        return mapView
    }

    private func applyLayer(_ layer: MapLayerStyle, to mapView: MKMapView) {
        for overlay in mapView.overlays where overlay is MKTileOverlay {
            mapView.removeOverlay(overlay)
        }
        switch layer {
        case .standard:
            let cfg = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .default)
            cfg.showsTraffic = false
            mapView.preferredConfiguration = cfg
        case .muted:
            let cfg = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
            cfg.showsTraffic = false
            mapView.preferredConfiguration = cfg
        case .hybrid:
            let cfg = MKHybridMapConfiguration(elevationStyle: .realistic)
            mapView.preferredConfiguration = cfg
        case .cyclosm:
            let cfg = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            mapView.preferredConfiguration = cfg
            let tile = CachingCyclingTileOverlay(style: .cyclosm)
            mapView.addOverlay(tile, level: .aboveLabels)
        case .opentopo:
            let cfg = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            mapView.preferredConfiguration = cfg
            let tile = CachingCyclingTileOverlay(style: .opentopo)
            mapView.addOverlay(tile, level: .aboveLabels)
        }
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self

        // 1. Update Base Layer ONLY when layer actually changes
        if context.coordinator.lastLayer != mapLayer {
            context.coordinator.lastLayer = mapLayer
            applyLayer(mapLayer, to: mapView)
        }

        // 2. Update Route Polylines ONLY when geometry or color mode changes
        let geomHash = "\(geometry.count)-\(geometry.first?.lat ?? 0)-\(geometry.last?.lon ?? 0)-\(colorOverlay.rawValue)"
        if context.coordinator.lastGeomHash != geomHash {
            context.coordinator.lastGeomHash = geomHash
            for overlay in mapView.overlays where overlay is MKPolyline {
                mapView.removeOverlay(overlay)
            }
            if colorOverlay == .grade && elevationProfile.count >= 2 {
                for i in 1..<elevationProfile.count {
                    let a = elevationProfile[i - 1]
                    let b = elevationProfile[i]
                    var coords = [
                        CLLocationCoordinate2D(latitude: a.lat, longitude: a.lon),
                        CLLocationCoordinate2D(latitude: b.lat, longitude: b.lon),
                    ]
                    let poly = GradeSegmentPolyline(coordinates: &coords, count: 2)
                    poly.strokeColor = Self.uiColor(forGrade: b.gradePct)
                    mapView.addOverlay(poly, level: .aboveRoads)
                }
            } else if geometry.count >= 2 {
                var coords = geometry.map { $0.coordinate }
                let poly = GradeSegmentPolyline(coordinates: &coords, count: coords.count)
                poly.strokeColor = UIColor(red: 1.0, green: 0.35, blue: 0.12, alpha: 1.0)
                mapView.addOverlay(poly, level: .aboveRoads)
            }
        }

        // 3. Update Annotations ONLY when waypoints/climbs/POIs/cursor change
        let annHash = "\(waypoints.count)-\(climbs.count)-\(pois.count)-\(scrubCoordinate?.latitude ?? -999)"
        if context.coordinator.lastAnnHash != annHash {
            context.coordinator.lastAnnHash = annHash
            let existing = mapView.annotations.filter { !($0 is MKUserLocation) }
            mapView.removeAnnotations(existing)

            var anns: [MKAnnotation] = []
            for (idx, wp) in waypoints.enumerated() {
                let label = idx == 0 ? "Start" : (idx == waypoints.count - 1 ? "Finish" : "Point \(idx + 1)")
                anns.append(RidePlotAnnotation(coordinate: wp.coordinate, title: wp.name ?? label, kind: .waypoint(idx + 1)))
            }
            for climb in climbs {
                anns.append(RidePlotAnnotation(
                    coordinate: CLLocationCoordinate2D(latitude: climb.summitLat, longitude: climb.summitLon),
                    title: climb.name,
                    subtitle: String(format: "%.1f%% avg · +%dm", climb.avgGradePct, Int(climb.elevationGainMeters)),
                    kind: .climb(climb.category)
                ))
            }
            for poi in pois {
                anns.append(RidePlotAnnotation(
                    coordinate: poi.coordinate,
                    title: poi.name,
                    subtitle: "\(poi.distanceOffRouteMeters)m off route",
                    kind: .poi(poi)
                ))
            }
            if let scrub = scrubCoordinate {
                anns.append(RidePlotAnnotation(coordinate: scrub, title: nil, kind: .scrubCursor))
            }
            mapView.addAnnotations(anns)
        }

        // 4. Fit route bounding box ONLY when explicitly triggered
        if context.coordinator.lastFitTrigger != fitTrigger && geometry.count >= 2 {
            context.coordinator.lastFitTrigger = fitTrigger
            var coords = geometry.map { $0.coordinate }
            let poly = MKPolyline(coordinates: &coords, count: coords.count)
            mapView.setVisibleMapRect(
                poly.boundingMapRect,
                edgePadding: UIEdgeInsets(top: 90, left: 40, bottom: 260, right: 40),
                animated: true
            )
        }

        // 5. One-tap "Center on Me" GPS recenter button
        if context.coordinator.lastCenterTrigger != centerOnUserTrigger {
            context.coordinator.lastCenterTrigger = centerOnUserTrigger
            let targetCoord = mapView.userLocation.location?.coordinate ?? LocationRideEngine.shared.currentLocation?.coordinate
            if let coord = targetCoord, CLLocationCoordinate2DIsValid(coord) {
                let region = MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
                )
                mapView.setRegion(region, animated: true)
            } else {
                LocationRideEngine.shared.requestPermission()
            }
        }

        // 6. Heading-up cockpit tracking mode (only applied when toggled on/off, never fighting manual pan)
        if context.coordinator.lastFollowHeading != followUserHeading {
            context.coordinator.lastFollowHeading = followUserHeading
            mapView.setUserTrackingMode(followUserHeading ? .followWithHeading : .none, animated: true)
        }
    }

    private static func uiColor(forGrade grade: Double) -> UIColor {
        switch grade {
        case ..<3.0: return UIColor(red: 0.14, green: 0.80, blue: 0.45, alpha: 1)
        case 3.0..<6.5: return UIColor(red: 0.96, green: 0.76, blue: 0.14, alpha: 1)
        case 6.5..<9.5: return UIColor(red: 1.0, green: 0.44, blue: 0.10, alpha: 1)
        case 9.5..<13.5: return UIColor(red: 0.94, green: 0.18, blue: 0.22, alpha: 1)
        default: return UIColor(red: 0.65, green: 0.05, blue: 0.22, alpha: 1)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: MapCanvasView
        var lastLayer: MapLayerStyle?
        var lastGeomHash: String = ""
        var lastAnnHash: String = ""
        var lastFitTrigger: Int = 0
        var lastCenterTrigger: Int = 0
        var lastFollowHeading: Bool = false
        var didInitialUserCenter: Bool = false

        init(_ parent: MapCanvasView) {
            self.parent = parent
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let mapView = gesture.view as? MKMapView, let onTap = parent.onMapTap else { return }
            let pt = gesture.location(in: mapView)
            let coord = mapView.convert(pt, toCoordinateFrom: mapView)
            onTap(coord)
        }

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            // Smoothly auto-center ONCE when first GPS lock arrives so user immediately sees their own area
            if !didInitialUserCenter, parent.waypoints.isEmpty, let loc = userLocation.location {
                didInitialUserCenter = true
                let region = MKCoordinateRegion(
                    center: loc.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.035, longitudeDelta: 0.035)
                )
                mapView.setRegion(region, animated: true)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tile = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tile)
            }
            if let poly = overlay as? GradeSegmentPolyline {
                let renderer = MKPolylineRenderer(polyline: poly)
                renderer.strokeColor = poly.strokeColor
                renderer.lineWidth = 5.5
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let ann = annotation as? RidePlotAnnotation else { return nil }
            let id = "RidePlotMarker"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: ann, reuseIdentifier: id)
            view.annotation = ann
            view.canShowCallout = true
            view.displayPriority = .defaultHigh

            switch ann.kind {
            case .waypoint(let num):
                view.markerTintColor = num == 1 ? .systemGreen : UIColor(red: 1.0, green: 0.35, blue: 0.12, alpha: 1)
                view.glyphText = "\(num)"
                view.glyphImage = nil
            case .climb(let cat):
                view.markerTintColor = .systemRed
                view.glyphText = cat
                view.glyphImage = nil
            case .poi(let poi):
                view.markerTintColor = UIColor(poi.tint)
                view.glyphText = nil
                view.glyphImage = UIImage(systemName: poi.icon)
            case .scrubCursor:
                view.markerTintColor = .cyan
                view.glyphText = nil
                view.glyphImage = UIImage(systemName: "bicycle")
                view.displayPriority = .required
            }
            return view
        }
    }
}
