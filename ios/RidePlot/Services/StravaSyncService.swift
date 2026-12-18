import Foundation
import AuthenticationServices
import UIKit

@MainActor
final class StravaSyncService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = StravaSyncService()

    @Published var clientID: String = UserDefaults.standard.string(forKey: "rideplot_strava_client_id") ?? "" {
        didSet { UserDefaults.standard.set(clientID, forKey: "rideplot_strava_client_id") }
    }
    @Published var clientSecret: String = UserDefaults.standard.string(forKey: "rideplot_strava_client_secret") ?? "" {
        didSet { UserDefaults.standard.set(clientSecret, forKey: "rideplot_strava_client_secret") }
    }
    @Published var isConnected: Bool = false
    @Published var athleteName: String?
    @Published var autoUploadEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoUploadEnabled, forKey: "rideplot_strava_autoupload") }
    }
    @Published var statusMessage: String?

    private var accessToken: String? {
        get { UserDefaults.standard.string(forKey: "rideplot_strava_access") }
        set { UserDefaults.standard.set(newValue, forKey: "rideplot_strava_access") }
    }
    private var refreshToken: String? {
        get { UserDefaults.standard.string(forKey: "rideplot_strava_refresh") }
        set { UserDefaults.standard.set(newValue, forKey: "rideplot_strava_refresh") }
    }
    private var expiresAt: Double {
        get { UserDefaults.standard.double(forKey: "rideplot_strava_exp") }
        set { UserDefaults.standard.set(newValue, forKey: "rideplot_strava_exp") }
    }

    private var authSession: ASWebAuthenticationSession?

    private override init() {
        super.init()
        if UserDefaults.standard.object(forKey: "rideplot_strava_autoupload") != nil {
            autoUploadEnabled = UserDefaults.standard.bool(forKey: "rideplot_strava_autoupload")
        }
        athleteName = UserDefaults.standard.string(forKey: "rideplot_strava_athlete")
        isConnected = (accessToken != nil && !(accessToken ?? "").isEmpty)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
    }

    func connect() {
        let cid = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let csec = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty, !csec.isEmpty else {
            statusMessage = "Enter your Strava API Client ID & Secret first (strava.com/settings/api)."
            return
        }

        let redirectURI = "rideplot://strava-callback"
        let scope = "read,activity:read_all,activity:write"
        guard let authURL = URL(string: "https://www.strava.com/oauth/mobile/authorize?client_id=\(cid)&redirect_uri=\(redirectURI)&response_type=code&approval_prompt=auto&scope=\(scope)") else {
            return
        }

        let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: "rideplot") { [weak self] callbackURL, error in
            guard let self else { return }
            if let error {
                Task { @MainActor in self.statusMessage = error.localizedDescription }
                return
            }
            guard let callbackURL,
                  let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
                  let code = components.queryItems?.first(where: { $0.name == "code" })?.value else {
                Task { @MainActor in self.statusMessage = "Strava authorization canceled." }
                return
            }
            Task { @MainActor in
                await self.exchangeCode(code)
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        self.authSession = session
        session.start()
    }

    func disconnect() {
        accessToken = nil
        refreshToken = nil
        expiresAt = 0
        athleteName = nil
        UserDefaults.standard.removeObject(forKey: "rideplot_strava_athlete")
        isConnected = false
        statusMessage = "Disconnected from Strava."
    }

    private func exchangeCode(_ code: String) async {
        guard let url = URL(string: "https://www.strava.com/oauth/token") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = [
            "client_id": clientID.trimmingCharacters(in: .whitespacesAndNewlines),
            "client_secret": clientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
            "code": code,
            "grant_type": "authorization_code",
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                statusMessage = "Strava token exchange failed."
                return
            }
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                accessToken = json["access_token"] as? String
                refreshToken = json["refresh_token"] as? String
                expiresAt = json["expires_at"] as? Double ?? 0
                if let athlete = json["athlete"] as? [String: Any] {
                    let first = athlete["firstname"] as? String ?? ""
                    let last = athlete["lastname"] as? String ?? ""
                    let full = "\(first) \(last)".trimmingCharacters(in: .whitespaces)
                    athleteName = full.isEmpty ? "Strava Cyclist" : full
                    UserDefaults.standard.set(athleteName, forKey: "rideplot_strava_athlete")
                }
                isConnected = true
                statusMessage = "Connected to Strava as \(athleteName ?? "Cyclist")"
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func ensureValidToken() async throws -> String {
        if let token = accessToken, Date().timeIntervalSince1970 < (expiresAt - 120) {
            return token
        }
        guard let refresh = refreshToken, let url = URL(string: "https://www.strava.com/oauth/token") else {
            throw NSError(domain: "RidePlot.Strava", code: 401, userInfo: [NSLocalizedDescriptionKey: "Reconnect Strava in Settings."])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = [
            "client_id": clientID.trimmingCharacters(in: .whitespacesAndNewlines),
            "client_secret": clientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
            "grant_type": "refresh_token",
            "refresh_token": refresh,
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newToken = json["access_token"] as? String else {
            throw NSError(domain: "RidePlot.Strava", code: 401, userInfo: [NSLocalizedDescriptionKey: "Strava token refresh failed."])
        }
        accessToken = newToken
        refreshToken = json["refresh_token"] as? String ?? refresh
        expiresAt = json["expires_at"] as? Double ?? 0
        return newToken
    }

    func uploadRide(_ ride: RecordedRide) async throws {
        let token = try await ensureValidToken()
        let gpxString = GPXCodec.exportRide(ride)
        guard let gpxData = gpxString.data(using: .utf8),
              let url = URL(string: "https://www.strava.com/api/v3/uploads") else { return }

        let boundary = "RidePlotBoundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func addField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        addField("name", ride.title)
        addField("description", "Recorded with RidePlot iOS")
        addField("data_type", "gpx")
        addField("sport_type", "Ride")
        addField("external_id", ride.id.uuidString)

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"rideplot.gpx\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/gpx+xml\r\n\r\n".data(using: .utf8)!)
        body.append(gpxData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        req.httpBody = body
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "RidePlot.Strava", code: 500, userInfo: [NSLocalizedDescriptionKey: "Strava upload rejected."])
        }
        statusMessage = "Uploaded \"\(ride.title)\" to Strava!"
    }
}
