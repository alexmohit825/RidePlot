import Foundation
import CoreLocation
import AVFoundation
import Combine
import UIKit

final class LocationRideEngine: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationRideEngine()

    @Published var currentLocation: CLLocation?
    @Published var currentHeadingDeg: Double = 0
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    // Live ride state
    @Published var isRecording: Bool = false
    @Published var isPaused: Bool = false
    @Published var activeRoute: SavedRoute?
    @Published var recordedTrack: [RecordedTrackPoint] = []
    @Published var elapsedSeconds: Double = 0
    @Published var movingSeconds: Double = 0
    @Published var distanceMeters: Double = 0
    @Published var elevationGainMeters: Double = 0
    @Published var currentSpeedMps: Double = 0
    @Published var maxSpeedMps: Double = 0
    @Published var currentGradePct: Double = 0

    // Navigation + ClimbPro state
    @Published var distanceAlongRouteMeters: Double = 0
    @Published var nextCue: NavigationCue?
    @Published var distanceToNextCueMeters: Double = 0
    @Published var isOffCourse: Bool = false
    @Published var offCourseDistanceMeters: Double = 0
    @Published var activeClimb: ClimbSegment?
    @Published var distanceToClimbSummitMeters: Double = 0
    @Published var climbElevationRemainingMeters: Double = 0
    @Published var climbProgressFraction: Double = 0

    // Live Safety Beacon
    @Published var isBeaconActive: Bool = false
    @Published var beaconLiveURL: String?
    private var beaconToken: String = UUID().uuidString.prefix(10).lowercased()
    private var lastBeaconPush: Date = .distantPast

    // Voice Navigation
    @Published var voiceEnabled: Bool = true
    private let synthesizer = AVSpeechSynthesizer()
    private var announcedPreCueIDs: Set<String> = []
    private var announcedTurnCueIDs: Set<String> = []
    private var lastOffCourseSpeech: Date = .distantPast

    private let manager = CLLocationManager()
    private var timer: Timer?
    private var rideStartDate: Date?
    private var lastLocation: CLLocation?
    private var lastElevation: Double?

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 2
        manager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = manager.authorizationStatus
        configureAudioSession()
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .mixWithOthers])
        try? session.setActive(true)
    }

    func loadRoute(_ route: SavedRoute?) {
        activeRoute = route
        announcedPreCueIDs.removeAll()
        announcedTurnCueIDs.removeAll()
        distanceAlongRouteMeters = 0
        nextCue = route?.cues.first
        updateNavigationState()
    }

    func startRide(with route: SavedRoute? = nil) {
        if let route { loadRoute(route) }
        isRecording = true
        isPaused = false
        rideStartDate = Date()
        recordedTrack.removeAll()
        elapsedSeconds = 0
        movingSeconds = 0
        distanceMeters = 0
        elevationGainMeters = 0
        maxSpeedMps = 0
        lastLocation = nil
        lastElevation = nil
        UIDevice.current.isBatteryMonitoringEnabled = true

        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, self.isRecording else { return }
            self.elapsedSeconds += 1
            if !self.isPaused && self.currentSpeedMps > 0.7 {
                self.movingSeconds += 1
            }
        }

        speak("RidePlot ride started. Have a safe ride.")
    }

    func togglePause() {
        isPaused.toggle()
        speak(isPaused ? "Ride paused." : "Ride resumed.")
    }

    func finishRide(store: RouteStore) -> RecordedRide? {
        guard isRecording else { return nil }
        isRecording = false
        isPaused = false
        timer?.invalidate()
        timer = nil
        manager.allowsBackgroundLocationUpdates = false

        if isBeaconActive {
            stopBeacon()
        }

        let avgSpd = movingSeconds > 5 ? (distanceMeters / movingSeconds) : 0
        let hrs = recordedTrack.compactMap { $0.heartRate }
        let pwrs = recordedTrack.compactMap { $0.powerWatts }

        let ride = RecordedRide(
            id: UUID(),
            title: activeRoute?.name ?? "RidePlot Ride",
            startedAt: rideStartDate ?? Date(),
            endedAt: Date(),
            distanceMeters: distanceMeters,
            elevationGainMeters: elevationGainMeters,
            movingTimeSeconds: movingSeconds,
            avgSpeedMps: avgSpd,
            maxSpeedMps: maxSpeedMps,
            avgHeartRate: hrs.isEmpty ? nil : hrs.reduce(0, +) / hrs.count,
            avgPowerWatts: pwrs.isEmpty ? nil : pwrs.reduce(0, +) / pwrs.count,
            track: recordedTrack
        )
        store.saveRide(ride)
        speak("Ride saved.")
        return ride
    }

    func startBeacon(riderName: String = "Alex") {
        beaconToken = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10)).lowercased()
        isBeaconActive = true
        pushBeaconUpdate(riderName: riderName, force: true)
    }

    func stopBeacon() {
        isBeaconActive = false
        guard let loc = currentLocation else { return }
        let token = beaconToken
        Task {
            _ = try? await RidePlotAPI.shared.updateBeacon(
                token: token,
                riderName: "RidePlot Rider",
                lat: loc.coordinate.latitude,
                lon: loc.coordinate.longitude,
                speedMph: 0,
                elevationFt: loc.altitude * 3.28084,
                distanceMi: distanceMeters / 1609.344,
                batteryPct: Int(UIDevice.current.batteryLevel * 100),
                isActive: false
            )
        }
    }

    private func pushBeaconUpdate(riderName: String = "RidePlot Rider", force: Bool = false) {
        guard isBeaconActive, let loc = currentLocation else { return }
        if !force && Date().timeIntervalSince(lastBeaconPush) < 15 { return }
        lastBeaconPush = Date()
        let token = beaconToken
        let spdMph = max(0, currentSpeedMps * 2.23694)
        let eleFt = loc.altitude * 3.28084
        let distMi = distanceMeters / 1609.344
        let bat = UIDevice.current.batteryLevel >= 0 ? Int(UIDevice.current.batteryLevel * 100) : -1

        Task { @MainActor in
            if let url = try? await RidePlotAPI.shared.updateBeacon(
                token: token,
                riderName: riderName,
                lat: loc.coordinate.latitude,
                lon: loc.coordinate.longitude,
                speedMph: spdMph,
                elevationFt: eleFt,
                distanceMi: distMi,
                batteryPct: bat,
                isActive: true
            ) {
                self.beaconLiveURL = url
            }
        }
    }

    func speak(_ text: String) {
        guard voiceEnabled else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.52
        synthesizer.speak(utterance)
    }

    // MARK: - CLLocationManagerDelegate
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
            manager.startUpdatingHeading()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        if newHeading.trueHeading >= 0 {
            currentHeadingDeg = newHeading.trueHeading
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 45 else { return }
        currentLocation = loc
        let spd = max(0, loc.speed)
        currentSpeedMps = spd
        if spd > maxSpeedMps { maxSpeedMps = spd }

        if isRecording && !isPaused {
            if let prev = lastLocation {
                let d = loc.distance(from: prev)
                if d >= 1.5 && d < 120 {
                    distanceMeters += d
                    if let prevEle = lastElevation {
                        let dEle = loc.altitude - prevEle
                        if dEle > 0.8 { elevationGainMeters += dEle }
                        currentGradePct = max(-25, min(25, (dEle / d) * 100))
                    }
                    lastElevation = loc.altitude
                }
            } else {
                lastElevation = loc.altitude
            }
            lastLocation = loc

            let ble = BLESensorHub.shared
            recordedTrack.append(RecordedTrackPoint(
                lat: loc.coordinate.latitude,
                lon: loc.coordinate.longitude,
                ele: loc.altitude,
                timestamp: loc.timestamp,
                speedMps: spd,
                heartRate: ble.heartRateBpm,
                cadenceRpm: ble.cadenceRpm,
                powerWatts: ble.powerWatts
            ))
        }

        updateNavigationState()
        pushBeaconUpdate()
    }

    private func updateNavigationState() {
        guard let route = activeRoute, let loc = currentLocation, !route.geometry.isEmpty else {
            activeClimb = nil
            isOffCourse = false
            return
        }

        // Find nearest point on route geometry
        var minDist = Double.greatestFiniteMagnitude
        var nearestCumDist: Double = distanceAlongRouteMeters
        for pt in route.geometry {
            let d = loc.distance(from: CLLocation(latitude: pt.lat, longitude: pt.lon))
            if d < minDist {
                minDist = d
                nearestCumDist = pt.cumDist
            }
        }

        offCourseDistanceMeters = minDist
        isOffCourse = minDist > 42
        if isOffCourse && isRecording && Date().timeIntervalSince(lastOffCourseSpeech) > 25 {
            lastOffCourseSpeech = Date()
            speak("Off course by \(Int(minDist)) meters.")
        }

        distanceAlongRouteMeters = nearestCumDist

        // Find next cue ahead
        if let upcoming = route.cues.first(where: { $0.distanceFromStartMeters > nearestCumDist - 15 }) {
            nextCue = upcoming
            let rem = max(0, upcoming.distanceFromStartMeters - nearestCumDist)
            distanceToNextCueMeters = rem

            if isRecording {
                if rem <= 250 && rem > 60 && !announcedPreCueIDs.contains(upcoming.id) {
                    announcedPreCueIDs.insert(upcoming.id)
                    speak("In 200 meters, \(upcoming.verbalInstruction)")
                } else if rem <= 45 && !announcedTurnCueIDs.contains(upcoming.id) {
                    announcedTurnCueIDs.insert(upcoming.id)
                    speak(upcoming.verbalInstruction)
                }
            }
        } else {
            nextCue = nil
            distanceToNextCueMeters = 0
        }

        // Live ClimbPro detection (activates 200m before climb start until summit)
        if let climb = route.climbs.first(where: {
            nearestCumDist >= ($0.startDistMeters - 200) && nearestCumDist <= ($0.endDistMeters + 30)
        }) {
            activeClimb = climb
            let remDist = max(0, climb.endDistMeters - nearestCumDist)
            distanceToClimbSummitMeters = remDist
            let progress = max(0, min(1, (nearestCumDist - climb.startDistMeters) / max(1, climb.lengthMeters)))
            climbProgressFraction = progress
            climbElevationRemainingMeters = max(0, climb.elevationGainMeters * (1.0 - progress))
        } else {
            activeClimb = nil
        }
    }
}
