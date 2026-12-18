import Foundation
import CoreLocation

final class GPXCodec {
    static func exportRoute(_ route: SavedRoute) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="RidePlot iOS" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>\(escapeXML(route.name))</name>
          </metadata>
        """

        // Export cues (including custom cues) as GPX waypoints for Garmin/Wahoo compatibility
        for cue in route.cues {
            xml += """
              <wpt lat="\(cue.lat)" lon="\(cue.lon)">
                <name>\(escapeXML(cue.instruction))</name>
                <type>\(cue.isCustom ? "CustomCue" : "Cue")</type>
              </wpt>
            """
        }

        xml += """
          <trk>
            <name>\(escapeXML(route.name))</name>
            <trkseg>
        """

        for pt in route.geometry {
            let nearestEle = route.elevationProfile.min(by: { abs($0.cumDist - pt.cumDist) < abs($1.cumDist - pt.cumDist) })?.ele ?? 0
            xml += "      <trkpt lat=\"\(pt.lat)\" lon=\"\(pt.lon)\"><ele>\(String(format: "%.1f", nearestEle))</ele></trkpt>\n"
        }

        xml += """
            </trkseg>
          </trk>
        </gpx>
        """
        return xml
    }

    static func exportRide(_ ride: RecordedRide) -> String {
        let iso = ISO8601DateFormatter()
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="RidePlot iOS" xmlns="http://www.topografix.com/GPX/1/1">
          <trk>
            <name>\(escapeXML(ride.title))</name>
            <trkseg>
        """
        for pt in ride.track {
            xml += "      <trkpt lat=\"\(pt.lat)\" lon=\"\(pt.lon)\"><ele>\(String(format: "%.1f", pt.ele))</ele><time>\(iso.string(from: pt.timestamp))</time></trkpt>\n"
        }
        xml += """
            </trkseg>
          </trk>
        </gpx>
        """
        return xml
    }

    static func parseGPX(data: Data, defaultName: String = "Imported GPX Route") -> SavedRoute? {
        let delegate = GPXParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), delegate.points.count >= 2 else { return nil }

        var geometry: [RoutePoint] = []
        var elevProfile: [ElevationSample] = []
        var cumDist: Double = 0
        var gain: Double = 0
        var loss: Double = 0

        for i in 0..<delegate.points.count {
            let p = delegate.points[i]
            var grade = 0.0
            if i > 0 {
                let prev = delegate.points[i - 1]
                let d = CLLocation(latitude: prev.lat, longitude: prev.lon)
                    .distance(from: CLLocation(latitude: p.lat, longitude: p.lon))
                cumDist += d
                let dEle = p.ele - prev.ele
                if dEle > 0.6 { gain += dEle }
                else if dEle < -0.6 { loss += abs(dEle) }
                if d > 1 { grade = max(-25, min(25, (dEle / d) * 100)) }
            }
            geometry.append(RoutePoint(lat: p.lat, lon: p.lon, cumDist: cumDist))
            if i % max(1, delegate.points.count / 180) == 0 || i == delegate.points.count - 1 {
                elevProfile.append(ElevationSample(lat: p.lat, lon: p.lon, ele: p.ele, cumDist: cumDist, gradePct: grade))
            }
        }

        let startWP = RouteWaypoint(lat: delegate.points.first!.lat, lon: delegate.points.first!.lon, name: "Start")
        let endWP = RouteWaypoint(lat: delegate.points.last!.lat, lon: delegate.points.last!.lon, name: "Finish")

        return SavedRoute(
            id: UUID(),
            name: delegate.name.isEmpty ? defaultName : delegate.name,
            createdAt: Date(),
            profile: .gravel,
            distanceMeters: cumDist,
            estimatedDurationSeconds: cumDist / 6.0,
            elevationGainMeters: gain,
            elevationLossMeters: loss,
            trafficStressScore: 2.0,
            waypoints: [startWP, endWP],
            geometry: geometry,
            elevationProfile: elevProfile,
            surfaceBreakdown: [BreakdownSlice(type: "unknown", distanceMeters: cumDist, percentage: 100)],
            waytypeBreakdown: [BreakdownSlice(type: "other", distanceMeters: cumDist, percentage: 100)],
            climbs: [],
            cues: delegate.cues,
            weather: WeatherTimeline(
                samples: [],
                summary: WeatherSummary(headwindPct: 0, tailwindPct: 0, crosswindPct: 0, maxWindMph: 0, maxRainProb: 0)
            ),
            offlineCorridorCached: false
        )
    }

    private static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

private final class GPXParserDelegate: NSObject, XMLParserDelegate {
    struct RawPt { let lat: Double; let lon: Double; var ele: Double }
    var name: String = ""
    var points: [RawPt] = []
    var cues: [NavigationCue] = []

    private var currentElement = ""
    private var currentText = ""
    private var pendingLat: Double?
    private var pendingLon: Double?
    private var pendingEle: Double = 0
    private var inWpt = false
    private var wptName = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName.lowercased()
        currentText = ""
        if currentElement == "trkpt" || currentElement == "rtept" {
            pendingLat = Double(attributeDict["lat"] ?? "")
            pendingLon = Double(attributeDict["lon"] ?? "")
            pendingEle = 0
        } else if currentElement == "wpt" {
            inWpt = true
            pendingLat = Double(attributeDict["lat"] ?? "")
            pendingLon = Double(attributeDict["lon"] ?? "")
            wptName = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let el = elementName.lowercased()
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if el == "name" {
            if inWpt {
                wptName = trimmed
            } else if name.isEmpty {
                name = trimmed
            }
        } else if el == "ele" {
            pendingEle = Double(trimmed) ?? 0
        } else if el == "trkpt" || el == "rtept" {
            if let lat = pendingLat, let lon = pendingLon {
                points.append(RawPt(lat: lat, lon: lon, ele: pendingEle))
            }
            pendingLat = nil
            pendingLon = nil
        } else if el == "wpt" {
            if let lat = pendingLat, let lon = pendingLon, !wptName.isEmpty {
                cues.append(NavigationCue(
                    id: UUID().uuidString,
                    index: cues.count,
                    distanceFromStartMeters: 0,
                    instruction: wptName,
                    verbalInstruction: wptName,
                    streetNames: nil,
                    maneuverType: 0,
                    lat: lat,
                    lon: lon,
                    isCustom: true
                ))
            }
            inWpt = false
            pendingLat = nil
            pendingLon = nil
        }
    }
}
