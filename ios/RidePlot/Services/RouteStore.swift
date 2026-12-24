import Foundation

final class RouteStore: ObservableObject {
    static let shared = RouteStore()

    @Published var savedRoutes: [SavedRoute] = []
    @Published var recordedRides: [RecordedRide] = []
    @Published var unitSystem: UnitSystem = .imperial {
        didSet { UserDefaults.standard.set(unitSystem.rawValue, forKey: "rideplot_units") }
    }
    @Published var defaultSpeedMph: Double = 14.0 {
        didSet { UserDefaults.standard.set(defaultSpeedMph, forKey: "rideplot_speed") }
    }
    @Published var completedRideCount: Int = 0 {
        didSet { UserDefaults.standard.set(completedRideCount, forKey: "rideplot_completed_count") }
    }

    private let routesURL: URL
    private let ridesURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        routesURL = docs.appendingPathComponent("rideplot_routes.json")
        ridesURL = docs.appendingPathComponent("rideplot_rides.json")

        if let raw = UserDefaults.standard.string(forKey: "rideplot_units"),
           let u = UnitSystem(rawValue: raw) {
            unitSystem = u
        }
        let spd = UserDefaults.standard.double(forKey: "rideplot_speed")
        if spd >= 5 { defaultSpeedMph = spd }
        completedRideCount = UserDefaults.standard.integer(forKey: "rideplot_completed_count")

        loadAll()

        // Seed curated starter routes on first launch so new riders & reviewers can explore immediately
        if !UserDefaults.standard.bool(forKey: "rideplot_seeded_samples_v1") {
            if savedRoutes.isEmpty {
                savedRoutes = SampleRoutes.curatedStarterRoutes()
                persistRoutes()
            }
            UserDefaults.standard.set(true, forKey: "rideplot_seeded_samples_v1")
        }
    }

    private func loadAll() {
        if let data = try? Data(contentsOf: routesURL),
           let decoded = try? JSONDecoder().decode([SavedRoute].self, from: data) {
            savedRoutes = decoded
        }
        if let data = try? Data(contentsOf: ridesURL),
           let decoded = try? JSONDecoder().decode([RecordedRide].self, from: data) {
            recordedRides = decoded
        }
    }

    func saveRoute(_ route: SavedRoute) {
        if let idx = savedRoutes.firstIndex(where: { $0.id == route.id }) {
            savedRoutes[idx] = route
        } else {
            savedRoutes.insert(route, at: 0)
        }
        persistRoutes()
    }

    func deleteRoute(at offsets: IndexSet) {
        savedRoutes.remove(atOffsets: offsets)
        persistRoutes()
    }

    func saveRide(_ ride: RecordedRide) {
        recordedRides.insert(ride, at: 0)
        completedRideCount += 1
        persistRides()
    }

    func deleteRide(at offsets: IndexSet) {
        recordedRides.remove(atOffsets: offsets)
        persistRides()
    }

    private func persistRoutes() {
        if let data = try? JSONEncoder().encode(savedRoutes) {
            try? data.write(to: routesURL, options: .atomic)
        }
    }

    private func persistRides() {
        if let data = try? JSONEncoder().encode(recordedRides) {
            try? data.write(to: ridesURL, options: .atomic)
        }
    }
}
