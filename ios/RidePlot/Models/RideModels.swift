import Foundation
import CoreLocation
import SwiftUI

enum RideProfile: String, CaseIterable, Codable, Identifiable {
    case road
    case gravel
    case mtb
    case quiet
    case ebike

    var id: String { rawValue }

    var title: String {
        switch self {
        case .road: return "Road"
        case .gravel: return "Gravel"
        case .mtb: return "MTB"
        case .quiet: return "Quiet"
        case .ebike: return "E-Bike"
        }
    }

    var icon: String {
        switch self {
        case .road: return "bicycle"
        case .gravel: return "road.lanes.curved.right"
        case .mtb: return "mountain.2.fill"
        case .quiet: return "leaf.fill"
        case .ebike: return "bolt.fill"
        }
    }
}

enum MapLayerStyle: String, CaseIterable, Identifiable {
    case standard = "Smooth Vector"
    case muted = "Dark Vector"
    case hybrid = "Satellite"
    case cyclosm = "CyclOSM"
    case opentopo = "Topo"

    var id: String { rawValue }
}

enum RouteColorOverlay: String, CaseIterable, Identifiable {
    case ember = "Route"
    case grade = "Grade"

    var id: String { rawValue }
}

struct RouteWaypoint: Codable, Identifiable, Equatable {
    let id: UUID
    var lat: Double
    var lon: Double
    var name: String?

    init(id: UUID = UUID(), lat: Double, lon: Double, name: String? = nil) {
        self.id = id
        self.lat = lat
        self.lon = lon
        self.name = name
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

struct RoutePoint: Codable, Hashable {
    let lat: Double
    let lon: Double
    let cumDist: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

struct ElevationSample: Codable, Identifiable, Hashable {
    var id: Double { cumDist }
    let lat: Double
    let lon: Double
    let ele: Double
    let cumDist: Double
    let gradePct: Double
}

struct BreakdownSlice: Codable, Identifiable, Hashable {
    var id: String { type }
    let type: String
    let distanceMeters: Double
    let percentage: Double

    var displayLabel: String {
        switch type {
        case "paved": return "Paved"
        case "paved_rough": return "Rough Paved"
        case "gravel": return "Gravel"
        case "dirt": return "Dirt"
        case "singletrack": return "Singletrack"
        case "cycleway": return "Bike Path"
        case "quiet_road": return "Quiet Road"
        case "main_road": return "Main Road"
        case "track": return "Track"
        case "trail": return "Trail"
        default: return type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var color: Color {
        switch type {
        case "paved": return Color(red: 0.16, green: 0.56, blue: 0.98)
        case "paved_rough": return Color(red: 0.36, green: 0.68, blue: 0.95)
        case "gravel": return Color(red: 0.95, green: 0.62, blue: 0.14)
        case "dirt": return Color(red: 0.76, green: 0.44, blue: 0.20)
        case "singletrack": return Color(red: 0.85, green: 0.28, blue: 0.22)
        case "cycleway": return Color(red: 0.14, green: 0.78, blue: 0.52)
        case "quiet_road": return Color(red: 0.24, green: 0.62, blue: 0.96)
        case "main_road": return Color(red: 0.96, green: 0.38, blue: 0.24)
        case "track": return Color(red: 0.88, green: 0.60, blue: 0.18)
        case "trail": return Color(red: 0.64, green: 0.42, blue: 0.94)
        default: return .gray
        }
    }
}

struct ClimbProfileSlice: Codable, Identifiable, Hashable {
    var id: Double { startDistMeters }
    let startDistMeters: Double
    let endDistMeters: Double
    let elevationMeters: Double
    let gradePct: Double

    var gradeColor: Color {
        switch gradePct {
        case ..<4.0: return Color(red: 0.18, green: 0.80, blue: 0.44)
        case 4.0..<7.0: return Color(red: 0.96, green: 0.76, blue: 0.14)
        case 7.0..<10.0: return Color(red: 1.0, green: 0.46, blue: 0.10)
        case 10.0..<14.0: return Color(red: 0.94, green: 0.18, blue: 0.22)
        default: return Color(red: 0.65, green: 0.05, blue: 0.20)
        }
    }
}

struct ClimbSegment: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let category: String
    let startDistMeters: Double
    let endDistMeters: Double
    let lengthMeters: Double
    let elevationGainMeters: Double
    let avgGradePct: Double
    let maxGradePct: Double
    let climbScore: Double
    let startLat: Double
    let startLon: Double
    let summitLat: Double
    let summitLon: Double
    let profileSlices: [ClimbProfileSlice]
}

struct NavigationCue: Codable, Identifiable, Hashable {
    let id: String
    let index: Int
    let distanceFromStartMeters: Double
    var instruction: String
    var verbalInstruction: String
    let streetNames: [String]?
    let maneuverType: Int
    let lat: Double
    let lon: Double
    var isCustom: Bool

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var sfSymbol: String {
        if isCustom { return "flag.fill" }
        switch maneuverType {
        case 9, 10, 11: return "arrow.turn.up.right"
        case 14, 15, 16: return "arrow.turn.up.left"
        case 12, 13: return "arrow.uturn.down"
        case 4, 5, 6: return "flag.checkered"
        case 26, 27: return "arrow.triangle.2.circlepath"
        default: return "arrow.up"
        }
    }
}

struct WeatherSample: Codable, Identifiable, Hashable {
    var id: Double { distanceMeters }
    let distanceMeters: Double
    let lat: Double
    let lon: Double
    let etaISO: String
    let legBearingDeg: Double
    let windSpeedMph: Double
    let windFromDeg: Double
    let windEffect: String
    let tempF: Double
    let precipProbPct: Double
    let weatherCode: Int

    var effectColor: Color {
        switch windEffect {
        case "tailwind": return Color(red: 0.16, green: 0.82, blue: 0.52)
        case "headwind": return Color(red: 0.96, green: 0.28, blue: 0.24)
        default: return Color(red: 0.98, green: 0.72, blue: 0.16)
        }
    }
}

struct WeatherSummary: Codable, Hashable {
    let headwindPct: Double
    let tailwindPct: Double
    let crosswindPct: Double
    let maxWindMph: Double
    let maxRainProb: Double
}

struct WeatherTimeline: Codable, Hashable {
    let samples: [WeatherSample]
    let summary: WeatherSummary
}

struct CorridorPOI: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let category: String
    let lat: Double
    let lon: Double
    let distanceOffRouteMeters: Double
    let distanceAlongRouteMeters: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var icon: String {
        switch category {
        case "water": return "drop.fill"
        case "cafe": return "cup.and.saucer.fill"
        case "bike_shop": return "wrench.and.screwdriver.fill"
        case "repair": return "gearshape.fill"
        case "restroom": return "figure.stand"
        default: return "mappin.circle.fill"
        }
    }

    var tint: Color {
        switch category {
        case "water": return .cyan
        case "cafe": return .orange
        case "bike_shop": return .green
        case "repair": return .yellow
        case "restroom": return .purple
        default: return .blue
        }
    }
}

struct RouteAPIResponse: Codable {
    let profile: String
    let distanceMeters: Double
    let estimatedDurationSeconds: Double
    let elevationGainMeters: Double
    let elevationLossMeters: Double
    let trafficStressScore: Double
    let geometry: [RoutePoint]
    let elevationProfile: [ElevationSample]
    let surfaceBreakdown: [BreakdownSlice]
    let waytypeBreakdown: [BreakdownSlice]
    let climbs: [ClimbSegment]
    let cues: [NavigationCue]
    let weather: WeatherTimeline
}

struct SavedRoute: Codable, Identifiable {
    let id: UUID
    var name: String
    var createdAt: Date
    var profile: RideProfile
    var distanceMeters: Double
    var estimatedDurationSeconds: Double
    var elevationGainMeters: Double
    var elevationLossMeters: Double
    var trafficStressScore: Double
    var waypoints: [RouteWaypoint]
    var geometry: [RoutePoint]
    var elevationProfile: [ElevationSample]
    var surfaceBreakdown: [BreakdownSlice]
    var waytypeBreakdown: [BreakdownSlice]
    var climbs: [ClimbSegment]
    var cues: [NavigationCue]
    var weather: WeatherTimeline
    var offlineCorridorCached: Bool

    var ltsLabel: String {
        switch trafficStressScore {
        case ..<1.6: return "LTS 1 · Calm"
        case 1.6..<2.4: return "LTS 2 · Low Stress"
        case 2.4..<3.2: return "LTS 3 · Moderate"
        default: return "LTS 4 · High Traffic"
        }
    }

    var ltsColor: Color {
        switch trafficStressScore {
        case ..<1.6: return .green
        case 1.6..<2.4: return .mint
        case 2.4..<3.2: return .orange
        default: return .red
        }
    }
}

struct RecordedTrackPoint: Codable, Hashable {
    let lat: Double
    let lon: Double
    let ele: Double
    let timestamp: Date
    let speedMps: Double
    let heartRate: Int?
    let cadenceRpm: Int?
    let powerWatts: Int?
}

struct RecordedRide: Codable, Identifiable {
    let id: UUID
    var title: String
    let startedAt: Date
    var endedAt: Date
    var distanceMeters: Double
    var elevationGainMeters: Double
    var movingTimeSeconds: Double
    var avgSpeedMps: Double
    var maxSpeedMps: Double
    var avgHeartRate: Int?
    var avgPowerWatts: Int?
    var track: [RecordedTrackPoint]
}

struct RadarThreat: Identifiable, Equatable {
    let id: Int
    let distanceMeters: Int
    let closingSpeedKph: Int
    let threatLevel: Int // 1 = approaching, 2 = fast approaching

    var color: Color {
        threatLevel >= 2 ? .red : .orange
    }
}

enum UnitSystem: String, CaseIterable, Codable, Identifiable {
    case imperial = "Imperial (mi / ft)"
    case metric = "Metric (km / m)"

    var id: String { rawValue }

    func formatDistance(_ meters: Double) -> String {
        if self == .imperial {
            return String(format: "%.1f mi", meters / 1609.344)
        }
        return String(format: "%.1f km", meters / 1000.0)
    }

    func formatShortDistance(_ meters: Double) -> String {
        if self == .imperial {
            let feet = meters * 3.28084
            if feet < 1000 { return "\(Int(feet)) ft" }
            return String(format: "%.2f mi", meters / 1609.344)
        }
        if meters < 1000 { return "\(Int(meters)) m" }
        return String(format: "%.2f km", meters / 1000.0)
    }

    func formatElevation(_ meters: Double) -> String {
        if self == .imperial {
            return "\(Int((meters * 3.28084).rounded())) ft"
        }
        return "\(Int(meters.rounded())) m"
    }

    func formatSpeed(_ mps: Double) -> String {
        if self == .imperial {
            return String(format: "%.1f", max(0, mps * 2.23694))
        }
        return String(format: "%.1f", max(0, mps * 3.6))
    }

    var speedUnit: String {
        self == .imperial ? "mph" : "km/h"
    }
}
