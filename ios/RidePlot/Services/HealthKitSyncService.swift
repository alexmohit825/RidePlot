import Foundation
import HealthKit
import CoreLocation

@MainActor
final class HealthKitSyncService: ObservableObject {
    static let shared = HealthKitSyncService()

    @Published var isAvailable: Bool = HKHealthStore.isHealthDataAvailable()
    @Published var isAuthorized: Bool = false
    @Published var autoSyncEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoSyncEnabled, forKey: "rideplot_hk_autosync") }
    }
    @Published var lastSyncMessage: String?

    private let healthStore = HKHealthStore()

    private init() {
        if UserDefaults.standard.object(forKey: "rideplot_hk_autosync") != nil {
            autoSyncEnabled = UserDefaults.standard.bool(forKey: "rideplot_hk_autosync")
        }
        refreshAuthorizationState()
    }

    func refreshAuthorizationState() {
        guard isAvailable else {
            isAuthorized = false
            return
        }
        let status = healthStore.authorizationStatus(for: HKObjectType.workoutType())
        isAuthorized = (status == .sharingAuthorized)
    }

    func requestAuthorization() async throws {
        guard isAvailable else {
            throw NSError(domain: "RidePlot.HealthKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Apple Health is not available on this device."])
        }

        var shareTypes: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
        ]
        if let dist = HKObjectType.quantityType(forIdentifier: .distanceCycling) {
            shareTypes.insert(dist)
        }
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
            shareTypes.insert(energy)
        }

        var readTypes: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
        ]
        if let hr = HKObjectType.quantityType(forIdentifier: .heartRate) {
            readTypes.insert(hr)
        }
        if let dist = HKObjectType.quantityType(forIdentifier: .distanceCycling) {
            readTypes.insert(dist)
        }

        try await healthStore.requestAuthorization(toShare: shareTypes, read: readTypes)
        refreshAuthorizationState()
        lastSyncMessage = isAuthorized ? "Connected to Apple Health" : "Permission updated"
    }

    func saveRide(_ ride: RecordedRide) async throws {
        guard isAvailable else { return }
        if !isAuthorized {
            try await requestAuthorization()
        }

        let config = HKWorkoutConfiguration()
        config.activityType = .cycling
        config.locationType = .outdoor

        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: config, device: .local())
        try await builder.beginCollection(at: ride.startedAt)

        var samples: [HKSample] = []
        if ride.distanceMeters > 0, let distType = HKQuantityType.quantityType(forIdentifier: .distanceCycling) {
            let distQty = HKQuantity(unit: .meter(), doubleValue: ride.distanceMeters)
            samples.append(HKQuantitySample(type: distType, quantity: distQty, start: ride.startedAt, end: ride.endedAt))
        }

        // Estimate cycling active energy (~30 kcal per km + elevation bonus) when no power meter
        let estKcal: Double
        if let watts = ride.avgPowerWatts, watts > 0 {
            estKcal = Double(watts) * ride.movingTimeSeconds / 1000.0 // ~1 kJ mechanical ≈ 1 kcal metabolic
        } else {
            estKcal = (ride.distanceMeters / 1000.0) * 32.0 + (ride.elevationGainMeters * 0.15)
        }

        if estKcal > 1, let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) {
            let energyQty = HKQuantity(unit: .kilocalorie(), doubleValue: estKcal)
            samples.append(HKQuantitySample(type: energyType, quantity: energyQty, start: ride.startedAt, end: ride.endedAt))
        }

        if !samples.isEmpty {
            try await builder.addSamples(samples)
        }

        let metadata: [String: Any] = [
            HKMetadataKeyIndoorWorkout: false,
            HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: ride.elevationGainMeters),
            HKMetadataKeyExternalUUID: ride.id.uuidString,
        ]
        try await builder.addMetadata(metadata)
        try await builder.endCollection(at: ride.endedAt)
        guard let workout = try await builder.finishWorkout() else { return }

        // Attach GPS Route to Apple Fitness / Apple Health map
        if ride.track.count >= 2 {
            let routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: .local())
            let locations = ride.track.map { pt in
                CLLocation(
                    coordinate: CLLocationCoordinate2D(latitude: pt.lat, longitude: pt.lon),
                    altitude: pt.ele,
                    horizontalAccuracy: 10,
                    verticalAccuracy: 10,
                    course: -1,
                    speed: max(0, pt.speedMps),
                    timestamp: pt.timestamp
                )
            }
            try await routeBuilder.insertRouteData(locations)
            _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
        }

        lastSyncMessage = "Synced \"\(ride.title)\" to Apple Health"
    }
}
