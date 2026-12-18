import Foundation

enum RidePlotAPIError: LocalizedError {
    case invalidURL
    case serverError(Int, String)
    case decodingError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid RidePlot Gateway URL."
        case .serverError(let code, let detail):
            return "Gateway HTTP \(code): \(detail)"
        case .decodingError(let msg):
            return "Response parse error: \(msg)"
        }
    }
}

final class RidePlotAPI {
    static let shared = RidePlotAPI()
    static let baseURL = "https://rideplot-edge.mohalex.workers.dev"

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 35
        self.session = URLSession(configuration: config)
    }

    private func postJSON<Req: Encodable, Res: Decodable>(path: String, body: Req) async throws -> Res {
        guard let url = URL(string: Self.baseURL + path) else {
            throw RidePlotAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("RidePlot-iOS/1.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw RidePlotAPIError.serverError(0, "No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw RidePlotAPIError.serverError(http.statusCode, text)
        }
        do {
            return try JSONDecoder().decode(Res.self, from: data)
        } catch {
            throw RidePlotAPIError.decodingError(error.localizedDescription)
        }
    }

    struct RouteRequestBody: Encodable {
        struct WP: Encodable { let lat: Double; let lon: Double }
        let waypoints: [WP]
        let profile: String
        let avgSpeedMph: Double
        let startTimeISO: String?
    }

    func buildRoute(
        waypoints: [RouteWaypoint],
        profile: RideProfile,
        avgSpeedMph: Double = 14.0,
        startTime: Date = Date()
    ) async throws -> RouteAPIResponse {
        let iso = ISO8601DateFormatter().string(from: startTime)
        let req = RouteRequestBody(
            waypoints: waypoints.map { .init(lat: $0.lat, lon: $0.lon) },
            profile: profile.rawValue,
            avgSpeedMph: avgSpeedMph,
            startTimeISO: iso
        )
        return try await postJSON(path: "/api/route", body: req)
    }

    struct POIRequestBody: Encodable {
        let points: [RoutePoint]
        let radiusMeters: Double
    }

    struct POIResponseBody: Decodable {
        let pois: [CorridorPOI]
        let source: String
    }

    func fetchCorridorPOIs(points: [RoutePoint], radiusMeters: Double = 650) async throws -> [CorridorPOI] {
        let req = POIRequestBody(points: points, radiusMeters: radiusMeters)
        let res: POIResponseBody = try await postJSON(path: "/api/poi-corridor", body: req)
        return res.pois
    }

    struct BeaconRequestBody: Encodable {
        let token: String
        let riderName: String
        let lat: Double
        let lon: Double
        let speedMph: Double
        let elevationFt: Double
        let distanceMi: Double
        let batteryPct: Int
        let isActive: Bool
    }

    struct BeaconResponseBody: Decodable {
        let ok: Bool
        let token: String
        let liveUrl: String
    }

    func updateBeacon(
        token: String,
        riderName: String,
        lat: Double,
        lon: Double,
        speedMph: Double,
        elevationFt: Double,
        distanceMi: Double,
        batteryPct: Int,
        isActive: Bool
    ) async throws -> String {
        let req = BeaconRequestBody(
            token: token,
            riderName: riderName,
            lat: lat,
            lon: lon,
            speedMph: speedMph,
            elevationFt: elevationFt,
            distanceMi: distanceMi,
            batteryPct: batteryPct,
            isActive: isActive
        )
        let res: BeaconResponseBody = try await postJSON(path: "/api/beacon", body: req)
        return res.liveUrl
    }
}
